name = "moonbitstack/moonlog-config"

version = "0.1.1"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonlog"

license = "Apache-2.0"

keywords = [ "moonlog", "log", "config", "yaml", "toml", "json", "moonbit" ]

description = "Configuration loader and global hub for moonbitstack/moonlog."

source = "src"

import {
  "moonbitstack/moonlog@0.4.0",
  "moonbitstack/moonlog-file@0.1.1",
  "moonbitstack/moonlog-loki@0.1.1",
  "moonbitstack/moonlog-mail@0.1.1",
  "moonbitstack/moonjson@0.5.2",
  "moonbitstack/moonschema@0.3.2",
  "moonbitstack/moontoml@0.2.2",
  "moonbitstack/moonyaml@0.2.2",
}
