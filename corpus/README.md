# Test Corpora

`repos.json` holds a list of repos that host all of the `.vi`'s and otherwise used to build and test labwright. Fetch them with:

```bash
dart run tool/fetch_corpus.dart
```

This places the files into `corpus/vi/` and `corpus/seq/`. From then on, any corpus or snapshot tests should just work.
