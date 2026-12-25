name = "moonbitstack/moonlog"

version = "0.6.1"

source = "src"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonlog"

license = "Apache-2.0"

keywords = [
  "log",
  "logging",
  "logger",
  "structured-logging",
  "json",
  "logfmt",
  "levels",
  "file",
  "log-rotation",
  "loki",
  "grafana-loki",
  "email",
  "smtp",
  "stdout",
  "serilog",
  "slog",
  "tracing",
  "zap",
]

description = "Structured logging for MoonBit."

import {
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonzip@0.7.1",
  "moonbitstack/moonmail@0.3.1",
  "moonbitstack/moonfetch@0.4.1",
  "moonbitstack/moonyaml@0.3.1",
  "moonbitstack/moontoml@0.3.1",
  "moonbitstack/moonknob@0.4.0",
  "moonbitstack/moonjson@0.6.1",
  "moonbitstack/moonbase@0.7.0",
  "moonbitstack/moontls@0.11.1",
  "moonbitstack/moondate@0.3.0",
}
