# moonlog-config

Configuration loader and process-wide hub for [`moonbitstack/moonlog`](https://github.com/moonbitstack/moonlog).

Register a custom sink kind and parse a YAML deployment document:

```moonbit
struct Phone {
  number : String
}

impl @moonlog.Sink for Phone with fn write(self, entry) {
  println(self.number + ": " + entry.line)
  Ok(())
}
```

```moonbit
let phone = @config.Kind::new(
  "phone",
  slot => Phone::{ number: slot.text("phone").unwrap_or("") },
  keys=["phone"],
)
let document =
  #|sinks:
  #|  - kind: phone
  #|    name: alert
  #|    phone: "+1 555 0100"
let config = @config.Config::parse(document, kinds=[phone])
assert_eq(config.slots().length(), 1)
```

Load a deployment file and start the process-wide hub on native:

```moonbit native
let deployment = @config.Config::load(path="/etc/gateway.yaml")
@global.start(config=deployment)
@global.logger("gateway").info("serving", fields=[("port", @moonlog.Value::of_int(8080))])
@global.flush()
```
