# arktsx.cli

Typesafe CLI argument parsing library for ArkTS with a fluent builder API, typed argument access, subcommand support, and auto-generated help text.

## API

```typescript
import { Cli, Command, Args } from 'arktsx.cli'

// Build a CLI
const cli = new Cli('mytool')
  .description('My tool')
  .version('1.0.0')
  .flag('verbose', 'v', 'Verbose output')
  .stringOption('host', 'h', 'Host', 'localhost')
  .intOption('port', 'p', 'Port', 8080)
  .argument('input', 'Input file')

// Parse from argv (no args = reads CLI_ARGS env var, later real argc/argv)
const result = cli.parse()
// Or pass explicit argv for testing:
// const result = cli.parse(['mytool', '--host', 'example.com', 'file.txt'])

result.args.flag('verbose')         // boolean
result.args.getString('host')       // string | undefined
result.args.getInt('port')          // int | undefined
result.args.getFloat('timeout')     // float | undefined
result.args.positional('input')     // string | undefined
result.args.positionalAt(0)         // string | undefined

// Subcommands
const build = new Command('build').description('Build the project')
  .stringOption('target', 't', 'Build target', 'release')
  .action((args) => { /* handle build */ })
cli.addCommand(build)

// Parse + dispatch to subcommand action
cli.run()
```

## Conventions
- `--flag` / `-f` → boolean true
- `--option value` / `-o value` / `--option=value` → typed value
- `--` stops option parsing; rest become positionals
- `-abc` → three flags `-a`, `-b`, `-c`
- `--no-flag` → `flag('flag')` becomes false

## Dependencies
- `arktsx.io` — for `Process.current().getEnv()` (argv source)
