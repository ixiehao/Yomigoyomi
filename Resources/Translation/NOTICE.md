# Local machine translation

The embedded WebAssembly binary and its unmodified JavaScript loader are from
[@mkljczk/bergamot-translator 0.4.16](https://registry.npmjs.org/@mkljczk/bergamot-translator/-/bergamot-translator-0.4.16.tgz).
The binary identifies its Bergamot build as v0.4.5+96572c0. The corresponding source
and build instructions are available in the [Bergamot fork](https://codeberg.org/mkljczk/bergamot-translator)
and the [upstream Bergamot project](https://github.com/browsermt/bergamot-translator).
The loader and runtime are licensed under MPL-2.0. The models in `models.json`
come from the [Mozilla Firefox Translations registry](https://github.com/mozilla/translations)
and are licensed under MPL-2.0. The app fetches the pinned model data directly from Mozilla's storage bucket.
