#!/usr/bin/env python3
"""Converte il modello dei volti FaceNet (lo stesso dell'app Android, .tflite) in Core ML per il Mac.

Il modello ha pesi int8: qui vengono riportati in float e la rete viene ricostruita con coremltools
(MIL), così gira sul Neural Engine. Con --check confronta il risultato con TensorFlow Lite.

Uso: facenet_to_coreml.py facenet.tflite Stafir/FaceNet.mlpackage [--check]
"""
import sys

import numpy as np
import tflite
from tflite.BuiltinOperator import BuiltinOperator as B
from tflite.Padding import Padding
from tflite.ActivationFunctionType import ActivationFunctionType as Act

OPNAMES = {v: k for k, v in B.__dict__.items() if not k.startswith("_")}


def load(path):
    m = tflite.Model.GetRootAsModel(open(path, "rb").read(), 0)
    g = m.Subgraphs(0)

    def tensor_value(i):
        t = g.Tensors(i)
        buf = m.Buffers(t.Buffer()).DataAsNumpy()
        if isinstance(buf, int) or buf is None or len(buf) == 0:
            return None
        dt = {0: np.float32, 9: np.int8, 2: np.int32, 3: np.uint8, 1: np.float16}[t.Type()]
        a = np.frombuffer(buf.tobytes(), dtype=dt).reshape(t.ShapeAsNumpy() if t.ShapeLength() else ())
        q = t.Quantization()
        if dt in (np.int8, np.uint8) and q is not None and q.ScaleLength():
            s, z = q.ScaleAsNumpy().astype(np.float32), q.ZeroPointAsNumpy().astype(np.float32)
            shp = [1] * a.ndim
            if s.size > 1:
                shp[q.QuantizedDimension()] = -1
            a = (a.astype(np.float32) - z.reshape(shp)) * s.reshape(shp)
        elif dt == np.float16:
            a = a.astype(np.float32)
        return a

    ops = []
    for k in range(g.OperatorsLength()):
        op = g.Operators(k)
        code = m.OperatorCodes(op.OpcodeIndex())
        name = OPNAMES[max(code.BuiltinCode(), code.DeprecatedBuiltinCode())]
        ins = [int(i) for i in op.InputsAsNumpy()]
        outs = [int(i) for i in op.OutputsAsNumpy()]
        o = op.BuiltinOptions()
        opt = {}
        if name in ("CONV_2D", "DEPTHWISE_CONV_2D"):
            x = (tflite.Conv2DOptions if name == "CONV_2D" else tflite.DepthwiseConv2DOptions)()
            x.Init(o.Bytes, o.Pos)
            opt = dict(stride=(x.StrideH(), x.StrideW()), pad=x.Padding(), act=x.FusedActivationFunction(),
                       dil=(x.DilationHFactor(), x.DilationWFactor()))
        elif name in ("MAX_POOL_2D", "AVERAGE_POOL_2D"):
            x = tflite.Pool2DOptions(); x.Init(o.Bytes, o.Pos)
            opt = dict(stride=(x.StrideH(), x.StrideW()), pad=x.Padding(), act=x.FusedActivationFunction(),
                       k=(x.FilterHeight(), x.FilterWidth()))
        elif name == "CONCATENATION":
            x = tflite.ConcatenationOptions(); x.Init(o.Bytes, o.Pos)
            opt = dict(axis=x.Axis(), act=x.FusedActivationFunction())
        elif name in ("ADD", "MUL"):
            x = (tflite.AddOptions if name == "ADD" else tflite.MulOptions)(); x.Init(o.Bytes, o.Pos)
            opt = dict(act=x.FusedActivationFunction())
        elif name == "FULLY_CONNECTED":
            x = tflite.FullyConnectedOptions(); x.Init(o.Bytes, o.Pos)
            opt = dict(act=x.FusedActivationFunction())
        elif name == "MEAN":
            x = tflite.ReducerOptions(); x.Init(o.Bytes, o.Pos)
            opt = dict(keep=x.KeepDims())
        ops.append((name, ins, outs, opt))
    consts = {}
    for i in range(g.TensorsLength()):
        v = tensor_value(i)
        if v is not None:
            consts[i] = v
    shapes = {i: list(g.Tensors(i).ShapeAsNumpy()) for i in range(g.TensorsLength()) if g.Tensors(i).ShapeLength()}
    return ops, consts, int(g.Inputs(0)), int(g.Outputs(0)), shapes


def same_pad(n, k, s, d=1):
    ke = (k - 1) * d + 1
    out = -(-n // s)
    total = max((out - 1) * s + ke - n, 0)
    return total // 2, total - total // 2


def act(x, a):
    if a == Act.RELU:
        return np.maximum(x, 0)
    if a == Act.RELU6:
        return np.clip(x, 0, 6)
    if a == Act.NONE:
        return x
    raise ValueError(f"attivazione {a}")


def run_numpy(ops, consts, inp, out, x):
    """Esecuzione di riferimento in numpy (NHWC), per verificare la lettura del grafo."""
    v = dict(consts)
    v[inp] = x
    for name, ins, outs, o in ops:
        if name == "CONV_2D":
            a, w = v[ins[0]], v[ins[1]]
            b = v[ins[2]] if len(ins) > 2 and ins[2] >= 0 else 0
            co, kh, kw, ci = w.shape
            sh, sw = o["stride"]
            if o["pad"] == Padding.SAME:
                (pt, pb), (pl, pr) = same_pad(a.shape[1], kh, sh), same_pad(a.shape[2], kw, sw)
                a = np.pad(a, ((0, 0), (pt, pb), (pl, pr), (0, 0)))
            oh, ow = (a.shape[1] - kh) // sh + 1, (a.shape[2] - kw) // sw + 1
            cols = np.empty((oh, ow, kh, kw, ci), np.float32)
            for i in range(kh):
                for j in range(kw):
                    cols[:, :, i, j, :] = a[0, i:i + sh * oh:sh, j:j + sw * ow:sw, :]
            r = cols.reshape(oh * ow, -1) @ w.reshape(co, -1).T + b
            v[outs[0]] = act(r.reshape(1, oh, ow, co), o["act"])
        elif name == "MAX_POOL_2D":
            a = v[ins[0]]; kh, kw = o["k"]; sh, sw = o["stride"]
            if o["pad"] == Padding.SAME:
                (pt, pb), (pl, pr) = same_pad(a.shape[1], kh, sh), same_pad(a.shape[2], kw, sw)
                a = np.pad(a, ((0, 0), (pt, pb), (pl, pr), (0, 0)), constant_values=-np.inf)
            oh, ow = (a.shape[1] - kh) // sh + 1, (a.shape[2] - kw) // sw + 1
            r = np.full((1, oh, ow, a.shape[3]), -np.inf, np.float32)
            for i in range(kh):
                for j in range(kw):
                    r = np.maximum(r, a[:, i:i + sh * oh:sh, j:j + sw * ow:sw, :])
            v[outs[0]] = act(r, o["act"])
        elif name == "CONCATENATION":
            v[outs[0]] = act(np.concatenate([v[i] for i in ins], axis=o["axis"]), o["act"])
        elif name == "ADD":
            v[outs[0]] = act(v[ins[0]] + v[ins[1]], o["act"])
        elif name == "MUL":
            v[outs[0]] = act(v[ins[0]] * v[ins[1]], o["act"])
        elif name == "MEAN":
            axes = tuple(int(a) for a in np.atleast_1d(v[ins[1]]))
            v[outs[0]] = v[ins[0]].mean(axis=axes, keepdims=bool(o["keep"]))
        elif name == "FULLY_CONNECTED":
            a, w = v[ins[0]], v[ins[1]]
            b = v[ins[2]] if len(ins) > 2 and ins[2] >= 0 else 0
            v[outs[0]] = act(a.reshape(-1, w.shape[1]) @ w.T + b, o["act"])
        else:
            raise ValueError(f"operazione non gestita: {name}")
    return v[out]


def build_coreml(ops, consts, inp, out, shapes, path):
    import coremltools as ct
    from coremltools.converters.mil import Builder as mb
    from coremltools.converters.mil.mil import types

    def nchw(t):
        return t  # i tensori interni sono NCHW

    @mb.program(input_specs=[mb.TensorSpec(shape=(1, 160, 160, 3), dtype=types.fp32)])
    def prog(face):
        v = {inp: mb.transpose(x=face, perm=[0, 3, 1, 2])}
        rank4 = {inp}

        def relu(x, a):
            if a == Act.RELU:
                return mb.relu(x=x)
            if a == Act.RELU6:
                return mb.clip(x=x, alpha=0.0, beta=6.0)
            return x

        for name, ins, outs, o in ops:
            if name == "CONV_2D":
                w = consts[ins[1]].transpose(0, 3, 1, 2).astype(np.float32)
                b = consts[ins[2]].astype(np.float32) if len(ins) > 2 and ins[2] >= 0 else None
                pad = "same" if o["pad"] == Padding.SAME else "valid"
                y = mb.conv(x=v[ins[0]], weight=w, bias=b, strides=list(o["stride"]), pad_type=pad,
                            dilations=list(o["dil"]))
                v[outs[0]] = relu(y, o["act"]); rank4.add(outs[0])
            elif name == "MAX_POOL_2D":
                pad = "same" if o["pad"] == Padding.SAME else "valid"
                y = mb.max_pool(x=v[ins[0]], kernel_sizes=list(o["k"]), strides=list(o["stride"]), pad_type=pad)
                v[outs[0]] = relu(y, o["act"]); rank4.add(outs[0])
            elif name == "CONCATENATION":
                axis = {3: 1, -1: 1, 1: 2, 2: 3, 0: 0}[o["axis"]] if all(i in rank4 for i in ins) else o["axis"]
                v[outs[0]] = relu(mb.concat(values=[v[i] for i in ins], axis=axis), o["act"])
                if all(i in rank4 for i in ins):
                    rank4.add(outs[0])
            elif name in ("ADD", "MUL"):
                xs = []
                for i in ins:
                    if i in v:
                        xs.append(v[i])
                    else:
                        c = consts[i].astype(np.float32)
                        xs.append(c.reshape(1, -1, 1, 1) if c.ndim == 1 and ins[0] in rank4 else c)
                y = mb.add(x=xs[0], y=xs[1]) if name == "ADD" else mb.mul(x=xs[0], y=xs[1])
                v[outs[0]] = relu(y, o["act"])
                if any(i in rank4 for i in ins):
                    rank4.add(outs[0])
            elif name == "MEAN":
                axes = [{1: 2, 2: 3, 3: 1}[int(a)] for a in np.atleast_1d(consts[ins[1]])]
                y = mb.reduce_mean(x=v[ins[0]], axes=axes, keep_dims=bool(o["keep"]))
                v[outs[0]] = y
                if o["keep"]:
                    rank4.add(outs[0])
            elif name == "FULLY_CONNECTED":
                w = consts[ins[1]].astype(np.float32)
                b = consts[ins[2]].astype(np.float32) if len(ins) > 2 and ins[2] >= 0 else None
                x = mb.reshape(x=v[ins[0]], shape=[1, w.shape[1]])
                y = mb.linear(x=x, weight=w, bias=b) if b is not None else mb.linear(x=x, weight=w)
                v[outs[0]] = relu(y, o["act"])
            else:
                raise ValueError(f"operazione non gestita: {name}")
        return mb.identity(x=v[out], name="embedding")

    model = ct.convert(prog, convert_to="mlprogram", minimum_deployment_target=ct.target.macOS14,
                       compute_precision=ct.precision.FLOAT16)
    model.short_description = "FaceNet (128 valori per volto) per Stafir"
    model.save(path)
    return model


def main():
    src, dst = sys.argv[1], sys.argv[2]
    check = "--check" in sys.argv
    ops, consts, inp, out, shapes = load(src)
    print(f"{len(ops)} operazioni, {len(consts)} costanti")
    rng = np.random.default_rng(0)
    xs = [rng.standard_normal((1, 160, 160, 3)).astype(np.float32) for _ in range(3)]
    if check:
        from ai_edge_litert.interpreter import Interpreter
        it = Interpreter(model_path=src)
        it.allocate_tensors()
        ii, oo = it.get_input_details()[0]["index"], it.get_output_details()[0]["index"]
        ref = []
        for x in xs:
            it.set_tensor(ii, x); it.invoke(); ref.append(it.get_tensor(oo)[0].copy())
        for x, r in zip(xs, ref):
            n = run_numpy(ops, consts, inp, out, x)[0]
            c = float(n @ r / np.linalg.norm(n) / np.linalg.norm(r))
            print(f"numpy vs tflite: coseno {c:.5f}")
            assert c > 0.999, "lettura del grafo sbagliata"
    if dst == "-":
        return
    model = build_coreml(ops, consts, inp, out, shapes, dst)
    print("salvato", dst)
    if check and sys.platform == "darwin":
        import coremltools as ct
        for x, r in zip(xs, ref):
            for cu in (ct.ComputeUnit.CPU_ONLY, ct.ComputeUnit.ALL):
                mm = ct.models.MLModel(dst, compute_units=cu)
                e = mm.predict({"face": x})["embedding"].reshape(-1)
                c = float(e @ r / np.linalg.norm(e) / np.linalg.norm(r))
                print(f"Core ML ({cu.name}) vs tflite: coseno {c:.5f}")
                assert c > 0.995, "conversione Core ML sbagliata"


if __name__ == "__main__":
    main()
