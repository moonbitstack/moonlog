# moonlog-loki

Grafana Loki sink for [`moonbitstack/moonlog`](https://github.com/moonbitstack/moonlog).

```moonbit native
let hub = @moonlog.Hub::new(clock=fn() { 1_700_000_000_000_000_000L })
let loki = @loki.Loki::new(url="http://loki:3100", labels=[("job", "gateway")])
let _ = hub.add(loki.slot())
let report = loki.push()
assert_eq(report.sent, 0)
```
