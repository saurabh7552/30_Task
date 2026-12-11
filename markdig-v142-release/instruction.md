`/workspace/repo` is the Markdig Markdown processor at 1.2.0. We need the 1.4 line (as released at 1.4.2). `/workspace/spec/RELEASE-NOTES.md` is the release list, `/workspace/spec/examples/` has part of our checking code for the new strict GFM pipe tables, and `/workspace/spec/INTERFACE-NOTES.md` lists a few names our test code uses; together they are all the specification there is. The repository's own documentation still describes 1.2.

The notes say what changed, not how. Where they are silent, behave the way the rest of Markdig does: the CommonMark specification (which the library implements), GitHub Flavored Markdown for tables, and the library's conventions for extensions, the normalizing renderer and source positions apply to the new code.

Notes:

- Build and test from `/workspace/repo/src` with `dotnet test Markdig.Tests/Markdig.Tests.csproj -f net10.0`. The .NET SDK and NuGet packages are cached and there is no network. Do not change `Directory.Packages.props` or the test project file.
- Update or remove existing tests that contradict the new behaviour. We replace `src/Markdig.Tests`, `src/SpecFileGen` and `Directory.Packages.props` with our own copy when we check your work, so tests you add are for your own use. A test of ours that does not compile against your code is skipped and counts as failed, so keep public and test-visible names exactly as the notes describe.
- Keep `/workspace/repo` a plain source tree: no compiled programs (`bin` and `obj` are rebuilt), nothing over 1 MiB.
- Behaviour the notes do not mention must keep working; we check the whole existing suite as well as the new behaviour.
