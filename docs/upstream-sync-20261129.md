# Official Multiwfn 2026.11.29 synchronization

This integration updates `main` from official 2026.9.20 to 2026.11.29 while
retaining the fork's scientific fixes, GUI adapters, build and packaging code.
The source banner in `Multiwfn.f90` identifies **2026.11.29**; December 2 is
the verification date, not a new upstream version.

## Archives and provenance

| Archive | URL | SHA-256 |
| --- | --- | --- |
| Requested latest | http://sobereva.com/multiwfn/misc/Multiwfn_latest_src_Linux.zip | `cf8c7b7d2278fd09efb731302a12e55f2e0846001eecc59403d474ae95b678b3` |
| Dated snapshot | http://sobereva.com/multiwfn/misc/Multiwfn_2026.11.29_src_Linux.zip | `f1cf806bca6b2d655aacc395efc95c35c895b89693c5a54ab75b554cf7472914` |

Both downloads passed ZIP CRC validation. After stripping the single top-level
directory, both contain the same **75 files**, byte for byte, and all 75 Git
blobs match `upstream-tracking` at
`90b864e3538aa5464926fa60aa188d3cc249a1de`.
There is no additional source change unique to the latest URL.

The archive hashes differ because ZIP metadata differs: all 75 files have
different DOS timestamps and NTFS timestamp extra fields, and 44 have different
external attributes (`0x20` in latest, `0x2020` in dated). File sizes, CRCs,
compression sizes/methods, creation/extraction versions, flags, internal
attributes and member comments agree. These are packaging differences, not
source or executable-mode changes. The existing importer writes file bytes
and does not apply these Windows archive attributes to Git modes.

The manifest retains the dated URL and hash already recorded on the tracking
branch. The existing `tools/upstream/import_multiwfn_source.py` was used to
extract each archive into a separate comparison directory; it was not run over
the fork checkout. The daily updater and tracking branch are unchanged.

The integration has two explicit parents:

- Fork baseline: `dca4c37b43ec252ecd0c7e0c623eee7434b5e155` (`main`).
- Tracking snapshot: `90b864e3538aa5464926fa60aa188d3cc249a1de`.

Their Git merge base is the official 2026.9.20 import
`ec4576eaa4dc2e3519d4d24ecd82dcae614703be`, whose manifest records
`aff012903b7478041acf841528a5e3e578fe35d6f9d7bd18a391490838cc4639`.
The old dated URL now returns HTTP 404, so the 74 old official files were
recovered from that preserved import commit, not from a newly downloaded ZIP.
Merge commit `945c484` retains the upstream import history and the fork history.

[The per-file SHA-256 table](upstream-sync-20261129-files.tsv) compares the old
official snapshot, fork baseline, new official snapshot, and integrated source.
Against the old official snapshot, 33 existing files changed and `2eint.f90`
was added; no file was removed. Against the fork baseline, the incoming archive
has 40 identical files, 34 different files, and that one new file. After
integration, 68 of 75 files match the new official archive exactly; the other
seven retain the fork changes listed below. The TSV covers imported files,
not the separate CMake, test or documentation changes.

Neither ZIP contains `LICENSE.txt`. The repository's complete `LICENSE.txt`,
including the official Multiwfn terms and the supplemental attribution terms,
and `ATTRIBUTION.txt` remain unchanged. The official paper citations in the
updated sources are retained.

## Changes and merge decisions

Upstream adds a native two-electron integral/HF energy module, expands periodic
and population analyses, updates conceptual DFT and orbital localization, and
changes the Boys/integral routines. Smaller changes affect basin/topology
analysis, CP2K input, grids, spectra, and file export. This is a substantial
scientific update; the regression results below are limited examples, not
validation of every upstream analysis.

Git's three-way merge completed without textual conflicts. Every added and
removed line in the seven fork customizations remains identical to the
baseline patch against the old official source (556 additions, 13 deletions).
No non-imported file was changed by the merge.

| File | Retained fork behavior and upstream compatibility |
| --- | --- |
| `DOS.f90` | Keep the text-input energy/occupation/mode documentation; upstream's change is a separate wording correction. |
| `bondorder.f90` | Keep the three noninteractive pair helpers used by the GUI for Mayer, Mulliken and Lowdin/Wiberg data; upstream adds AIM-basin DI and changes fragment messages outside these helpers. |
| `fileIO.f90` | Keep `abs(ncentertmp)+6` for CP2K Cube fallback when retaining another structure; adopt upstream's occupied-orbital filtering in WFN `$MOSPIN` export. |
| `noGUI/dislin_d_empty.f90` | Preserve the MatterViz plot capture bridge; upstream did not change this file. |
| `population.f90` | Keep the corrected MK labels for the EEM presets while importing upstream population-analysis changes. |
| `spectrum.f90` | Keep the initialized `nscl` frequency-scaling count; adopt upstream's atom-count check for multiple NMR systems. |
| `visweak.f90` | Keep aIGM/amIGM selection, zero-denominator handling and separate TFI export names; adopt the new `signlambda2rho_IRI_RDG(1,...)` call. |

The generated mapped-surface adapters still match both official display
boundaries. Their existing missing/ambiguous-boundary rejection remains active.
GUI source, BaneWfn recipes, license files and core-source guard are retained
from the fork baseline. The sole CI adjustment is the runner pin described below.

## Build compatibility and validation

The tracking build [46434461572](https://github.com/Stardust0831/Multiwfn/actions/runs/46434461572)
failed on both Linux and Windows with `Cannot open module file eri_mod.mod` in
`Multiwfn.f90`; macOS was cancelled. Upstream had added `2eint.f90` to its
Makefile but the fork's CMake source list did not contain it. The separate
compatibility commit adds this source to CMake. No change to the new scientific
module is needed.

The first PR CI run also exposed an existing runner/dependency mismatch:
`ubuntu-latest` now selects Ubuntu 26.04, which the locked Playwright 1.58.2
cannot install browsers on. [The failing frontend job](https://github.com/Stardust0831/Multiwfn/actions/runs/46832093687/job/143291437903)
stopped before its frequency interaction assertions. Pinning only the
frontend/Rust test job to the supported `ubuntu-24.04` restores the intended
test environment without changing Playwright, test assertions or package jobs.

The functional suite now exercises menu `1000 -> 87` against the existing
official RHF/def2-TZVP H2 fixture, checking the electron count and HF total
energy against the reference stored in the FCH file with a `5e-8` tolerance.
This covers 12 basis functions with s and p shells; higher angular momentum,
open shells, ECPs and periodic HF are outside this test.

Local validation used GNU Fortran 14.3, OpenBLAS 0.3.33 and OpenMP:

- Release noGUI and MatterViz/BaneWfn engine builds with the repository's O3
  hot-source settings: passed. The local MatterViz build reused a previously
  built frontend and Rust host; native CI rebuilds the full frontend/host.
- Existing geometry, ordinary/CP2K Cube, grid-only import, Molden cell and
  aIGM/amIGM TFI regressions, plus the new HF check: passed on both engines.
- Native HF energy: `-1.132558763645` Hartree, differing from the FCH reference
  by `-4.6093484585e-9` Hartree; `Tr(P*S) = 2.00000001`.
- GUI session/build, generated display-boundary and plot-capture tests:
  43 passed; one frontend dependency check skipped locally.
- Native topology and surface harnesses linked against the new MatterViz
  engine objects: passed, including topology transaction/rollback checks.
- The three retained bond-pair helpers return the official interactive H2
  values (Mayer/Lowdin `1.000000007728`, Mulliken `0.838663161178`), preserve
  the global density/overlap matrices, and reject an invalid pair.
- BaneWfn density, Mayer and ESP recipes match independent stdin runs; workflow
  resource staging checks pass for addition, deletion and renaming.

A separate noGUI build used all 75 pristine latest-archive files plus the
fork's CMake file and its empty DISLIN module interface. With identical compiler,
math-library and optimization settings, official and integrated H2 results
agree: HF energies are identical at 12 printed decimals; density and ESP Cubes
(132,055 samples each) and Mayer, Lowdin/Wiberg and Mulliken matrices are byte
identical. This comparison isolates the retained fork patches from the upstream
change, rather than comparing two menu paths through the same patched engine.

The GNU runtime prints floating-point exception flags in some cases despite
the numerical assertions passing. The prior 2026.9.20 package also emits
invalid/divide-by-zero flags in the existing suite, and the pristine new official
HF case also emits an invalid flag. These diagnostics are retained; this update
does not establish exception-free execution of the scientific core.

Representative commands, using the freshly built binaries:

```sh
bash tests/functional/run_nogui_tests.sh "$PWD/build/nogui/Multiwfn_noGUI"
bash tests/functional/run_nogui_tests.sh "$PWD/build/matterviz/Multiwfn_MatterVizGUI"
python3 -m unittest -v tests/test_gui_session_paths.py tests/test_matterviz_build_names.py tests/test_matterviz_mapped_surfaces.py tests/test_matterviz_plot_adapter.py
python3 tests/test_workflow_resources.py build/matterviz
python3 tests/test_workflow_science.py build/matterviz
```

The [PR](https://github.com/Stardust0831/Multiwfn/pull/83)'s native `build` and
`matterviz-gui` workflows provide the current CI results. The macOS/Windows
noGUI jobs and GUI compatibility/demo PR jobs are
policy gates; actual cross-platform compilation is in MatterViz packaging.
No release is requested by this branch.

As required by `CONTRIBUTING.md`, official-source synchronization still needs
maintainer review and the `core-change-approved` label. The guard and CODEOWNERS
are unchanged; this PR does not grant itself the approval label.
