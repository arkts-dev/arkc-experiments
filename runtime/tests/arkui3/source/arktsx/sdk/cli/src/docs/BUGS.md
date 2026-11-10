**Combination of `oneline:true` + `textAlign` has no visual effect**

When `oneline:true` and `textOverflow` is not `Ellipsis`, the text line is measured at its
intrinsic (unbounded) width. Since the paragraph width equals the content width, there is no
extra space for `TextAlignment.Center` or `TextAlignment.End` to align within — the text always
appears left-aligned regardless of the `textAlign` value.

Workaround: set `textOverflow: TextOverflow.Ellipsis` to force constrained-width measurement,
or wrap the `Text` in a `Row`/`Container` with `contentHorizontalAlignment: Center`.

```ets
Text("Hello!", {
    oneline: true,
    textOverflow: TextOverflow.Ellipsis,
    textAlign: TextAlignment.Center,
})
```

**Color.create(0xHEX) produces unreliable colors**

On some platforms the frontend interprets large hex literals (`0xFFFFFFFF`) as
signed 32-bit integers (i.e., -1). The `Color.create` function takes a `long` parameter
but the internal `Color` constructor masks the value to a 32-bit `int`, so values
exceeding the signed int range may produce unexpected colors.

Workaround: always use `Color.rgb(r, g, b)` or `Color.rgb(r, g, b, a)` instead.
Named colors (`Color.White`, `Color.Black`, `Color.Transparent`) are safe.

```ets
// Color.rgb(r, g, b) — reliable channel-by-channel construction
const orange = Color.rgb(255, 159, 10)
```

**ButtonShapeType does not work**

Button component now does not react on applying ButtonShapeType.Equals property. Avoid
using it.