# ui.render_plan

Pure, zero-FFI ordered, device-independent render pass graph and external texture lease tracker (`namespace ui.render_plan`; `caps: []`). Tracks strictly backward pass dependencies, texture generations, and fences without crossing platform handles into the port.

## Key files

- `package.bd` — package manifest
- `contract.bd` — public `RenderPlan`, `Pass`, `PassId`, `Texture`, `Fence`, `PlanError`, and `LeaseTracker` API
- `plan.bd` — slot binding, generation retirement, and lease-tracking internals
- `plan_tests.bd` — unit tests

## Check & test

```sh
bdc check pkg/ui/render_plan/
bdc test pkg/ui/render_plan/
```
