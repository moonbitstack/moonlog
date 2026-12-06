# moonlog-file

Rotating file sink for [`moonbitstack/moonlog`](https://github.com/moonbitstack/moonlog).

```moonbit
let hub = @moonlog.Hub::new(clock=fn() { 1_700_000_000_000_000_000L })
let file = @file.File::new(
  path="/var/log/gateway/app.log",
  mkdir=true,
  rotation=@file.Rotation::new(size=64_000_000L),
  limits=@file.Limits::new(keep=7),
  compress=true,
)
let _ = hub.add(file.slot())
```
