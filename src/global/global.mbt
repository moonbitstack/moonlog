///|
let default_slot : String = "default"

///|
fn make_default_hub() -> @moonlog.Hub {
  let h = @moonlog.Hub::new()
  ignore(
    h.add(
      @moonlog.Slot::new(@moonlog.Lines::new(println), name=default_slot).layout(
        @moonlog.JsonLine::new(@moonlog.Ecs),
      ),
    ),
  ) catch {
    _ => ()
  }
  h
}

///|
let process_hub : @ref.Ref[@moonlog.Hub] = @ref.Ref(make_default_hub())

///|
/// The process-wide default hub.
pub fn hub() -> @moonlog.Hub {
  process_hub.val
}

///|
/// A logger bound to the process-wide default hub under `target`.
pub fn logger(target~ : String = "app") -> @moonlog.Logger {
  process_hub.val.logger(target)
}

///|
/// Sets the minimum level on the process-wide hub.
pub fn set_level(level : @moonlog.Level) -> Unit {
  process_hub.val.set_level(level)
}

///|
/// Replaces the default sink on the process-wide hub.
pub fn set_sink(sink : &@moonlog.Sink, layout? : &@moonlog.Layout) -> Unit {
  let _ = process_hub.val.remove(default_slot)
  let slot = @moonlog.Slot::new(sink, name=default_slot)
  let slot = match layout {
    Some(l) => slot.layout(l)
    None => slot.layout(@moonlog.JsonLine::new(@moonlog.Ecs))
  }
  ignore(process_hub.val.add(slot)) catch {
    _ => ()
  }
}

///|
/// Replaces the default sink with a line callback.
pub fn set_writer(write : (String) -> Unit) -> Unit {
  set_sink(@moonlog.Lines::new(write))
}

///|
/// Logs a trace record to the process-wide default logger.
pub fn trace(
  msg : String,
  fields~ : Array[(String, @moonlog.Value)] = [],
) -> Unit {
  logger().trace(msg, fields~)
}

///|
/// Logs a debug record to the process-wide default logger.
pub fn debug(
  msg : String,
  fields~ : Array[(String, @moonlog.Value)] = [],
) -> Unit {
  logger().debug(msg, fields~)
}

///|
/// Logs an info record to the process-wide default logger.
pub fn info(
  msg : String,
  fields~ : Array[(String, @moonlog.Value)] = [],
) -> Unit {
  logger().info(msg, fields~)
}

///|
/// Logs a warn record to the process-wide default logger.
pub fn warn(
  msg : String,
  fields~ : Array[(String, @moonlog.Value)] = [],
) -> Unit {
  logger().warn(msg, fields~)
}

///|
/// Logs an error record to the process-wide default logger.
pub fn error(
  msg : String,
  fields~ : Array[(String, @moonlog.Value)] = [],
) -> Unit {
  logger().error(msg, fields~)
}

///|
/// Logs a fatal record to the process-wide default logger.
pub fn fatal(
  msg : String,
  fields~ : Array[(String, @moonlog.Value)] = [],
) -> Unit {
  logger().fatal(msg, fields~)
}
