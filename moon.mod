name = "moonbitstack/moonlog"

version = "0.8.2"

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
  "moonbitstack/moonzip@0.9.1",
  "moonbitstack/moonmail@0.5.1",
  "moonbitstack/moonfetch@0.6.1",
  "moonbitstack/moonyaml@0.4.1",
  "moonbitstack/moontoml@0.5.1",
  "moonbitstack/moonknob@0.5.1",
  "moonbitstack/moonjson@0.8.1",
  "moonbitstack/moonbase@0.9.0",
  "moonbitstack/moontls@0.13.1",
  "moonbitstack/moondate@0.6.1",
}
