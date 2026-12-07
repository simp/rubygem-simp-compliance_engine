### 2.0.0 / 2026-12-07
* **BREAKING**: Remove the `facts=`, `enforcement_tolerance=`, and `environment_data=` setters from `ComplianceEngine::Component` and `ComplianceEngine::Collection` (and their subclasses). They did not discard data already computed with the previous value, and a collection did not pass the value on to its components. Set these on the `ComplianceEngine::Data` object instead, which updates every collection and component built from it. For a component or collection that was not built from a `Data` object, call `invalidate_cache(data)`, which replaces all three values with those of the object passed. The readers are unchanged.
* **BREAKING**: `ComplianceEngine::Component#component=` is removed and `ComplianceEngine::Collection#collection=` is no longer public. Neither discarded data computed from the previous contents. The readers are unchanged.
* **BREAKING**: The merged data of a component is now deeply frozen. This is what `#to_h`, `#[]`, `#title`, `#description`, `#oval_ids`, `#controls`, `#identifiers`, and `#ces` return, along with `Check#settings`, `#type`, `#remediation`, and `#hiera`, and `Profile#checks`. Changing it raises `FrozenError`; before, a change silently altered the component's cached data. Use `Marshal.load(Marshal.dump(component.to_h))` to get a copy that can be changed. `ComplianceEngine::Data#hiera` still returns a Hash that can be changed.
* **BREAKING**: `ComplianceEngine::Collection#select` and `#reject` now call the block with the collection's own components and copy only the ones they keep, instead of copying every component first. A block that changes the component it is given now changes the original.
* Reduce the time and memory used by `ComplianceEngine::Data#check_mapping` and `#hiera`: a copied component reuses the merged data its source has already computed
* Fix `ComplianceEngine::Component#add` so that a fragment added after the component's merged data has been read is included in later results
* Build an RPM (`pupmod-simp-compliance_engine`) of the Puppet module for EL8, EL9, and EL10 and attach it to each GitHub release

### 1.2.1 / 2026-12-01
* Reduce memory use in `ComplianceEngine::Data#check_mapping` by dropping a redundant internal cache that held one entry per check for every profile or CE mapped
* Reduce memory use by keeping a single copy of each distinct string value in loaded compliance data
* Reduce memory use in `ComplianceEngine::Data#check_mapping` and `Collection#select`/`#reject` by no longer deep-copying loaded compliance data each time a collection is copied. The deeply frozen fragments returned by `#to_a` on a copied component (everything loaded from compliance data files) are now shared with the original and remain frozen

### 1.2.0 / 2026-10-17
* Allow OpenVox 9 (and Puppet 9) in the Puppet module's `metadata.json`
* Test with OpenVox 9: spec tests on Ruby 4.0 and JRuby 10.0, and acceptance tests against the `openvox9` collection alongside `openvox8`

### 1.1.0 / 2026-06-11
* Include `Enumerable` in `ComplianceEngine::Collection` so all collections (`Ces`, `Checks`, `Controls`, `Profiles`) gain the full Enumerable interface (`#each_with_object`, `#map`, `#reduce`, `#find`, ...); they defined `#each` but raised `NoMethodError` on these. The explicit `#select`/`#reject` still return Collections. (#127)

### 1.0.0 / 2026-06-04
* Declare the gem and Puppet module production-ready; no functional changes since 0.6.0

### 0.6.0 / 2026-05-05
* Honor explicit `false` in profile `checks` and `ces` mappings as exclusions that override positive matches (#117)
* Coerce non-String `zipfile.name` to `-` for buffer-opened zips (#121)
* Replace `Zip::File` handoff with `open_environment_zip_bytes` (#124)

### 0.5.0 / 2026-04-29
* Add JSON Schema for SCE data, exposed via `ComplianceEngine.schema` (#49)
* Add `ComplianceEngine::Tolerance` constants for enforcement tolerance levels (#107)
* Drop stale file data on environment rescan (#108)
* Handle malformed compliance data gracefully instead of raising (#111)
* Make dotfile loading opt-in (defaults to off) (#112)
* Accept `::Zip::File` objects directly in `EnvironmentLoader::Zip` (#114)
* Support `compliance_markup`-style parameter knockout prefixes
* Split `version.rb`: separate gem `VERSION` from data format validator (#104)

### 0.4.0 / 2026-04-20
* Route Puppet Hiera backend log messages through Puppet's logging system (#96)
* Fix JRuby compatibility: convert internal requires to require_relative so the library loads correctly inside Puppet Server / OpenVox Server when installed as a Puppet module rather than a standalone gem
* Replace PDK with puppet-modulebuilder for Puppet Forge builds
* Add Beaker acceptance test suite covering puppet apply, server/agent, cache leakage, and environment leakage scenarios

### 0.3.0 / 2026-03-19
* Hash-like Collection methods return Collection objects (#37)

### 0.2.2 / 2026-03-02
* Ensure that cloned/duped objects get independent collection instances

### 0.2.1 / 2026-02-12
* Turn off debugging in compliance_engine::enforcement function

### 0.2.0 / 2026-01-15
* Add Hiera backend (#33)

### 0.1.6 / 2026-01-08
* Add Ruby 4.0 support (#77)

### 0.1.5 / 2026-01-08
* Add rubyzip 3.x support (#69)

### 0.1.4 / 2025-06-04
* Use OpenVox in the dev container (#50)
* Sort glob entries to avoid more GHA test failures

### 0.1.3 / 2025-05-20
* Add dependency on observer gem (#47)
* Add Ruby 3.4 to testing matrix
* Sort directory entries to fix GHA test failures

### 0.1.2 / 2024-12-04
* Fix environment loading (#35)

### 0.1.1 / 2024-12-03
* Update README.md and other documentation
* Add a `version` CLI command

### 0.1.0 / 2024-12-03
* Initial release
