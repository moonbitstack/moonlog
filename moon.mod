name = "moonbitstack/moonlog"

version = "0.8.0"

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
  "pino",
  "bunyan",
  "structlog",
  "logstash",
  "ecs",
  "gelf",
  "opentelemetry",
  "w3c-trace-context",
  "tail-sampling",
  "redaction",
  "syslog",
  "uart",
]

description = "Structured logging for MoonBit."

import {
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonzip@0.8.1",
  "moonbitstack/moonmail@0.4.0",
  "moonbitstack/moonfetch@0.5.0",
  "moonbitstack/moonyaml@0.3.2",
  "moonbitstack/moontoml@0.4.0",
  "moonbitstack/moonknob@0.5.0",
  "moonbitstack/moonjson@0.7.0",
  "moonbitstack/moonbase@0.8.0",
  "moonbitstack/moontls@0.12.1",
  "moonbitstack/moondate@0.5.0",
}
