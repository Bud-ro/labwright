# labwright

The Labwright E2E test API and runner. If you're reading this NOTE that this testing API is pretty much vaporware at the moment. Stuff exists but it probably all needs re-designed. Hence this README is just a stub. In case it's not clear DO NOT use this.

The goal for this package is to create a [test](https://pub.dev/packages/test) or `integration_test`-style package that is well-suited to hardware testing. Some goals include:
- Tight integration with Dart's existing `--shard` feature. But since tests take _real world_ time to run and can have **ginormous** run times (upwards of 8 hrs) you probably want the ability to notate a test with how long it will take. Tests with no notation are assumed to take less than 10 seconds.
- A UI for running and observing tests?
- _Incredible_ logging tools. If you buy in to the scheme then I want to promise that you could figure out exactly what happened and what went wrong during a failed test, without the need to watch the test equipment for 8 hours, and without needing to add a print statement in the right spot proactively. Granted this _does_ have its limits, you need a DAQ plugged in watching the signals of interest. And high-speed signals might overwhelm you with too much log. 
- Tracing and observability tools. It should be possible to tag tests with a variety of things, and one of those should be `requirements` from the business.
- Special test runner behavior for special `hardware` tags.

## Extra Junk

Just some stuff I had tried out. `labwright init` will probably be real, but I'd honestly prefer to avoid requiring this to be a CLI tool. Just a library would be fantastic.

```bash
dart pub global activate --source path packages/labwright   # (pub.dev later)
labwright init          # generate an example e2e/ test folder
labwright run           # Run E2E tests. Equivalent to dart run e2e/main.dart
labwright scan          # list files with tests not plugged into main.dart
```
