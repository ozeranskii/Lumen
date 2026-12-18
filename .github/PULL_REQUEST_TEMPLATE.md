<!-- The title must follow Conventional Commits, for example "fix(lumenkit): keep the light name after a reset". -->

## Summary

<!-- What does this change and why? Link the issue it resolves, for example "Closes #12". -->

## Testing

<!-- How did you verify it? For Matter changes, name the light, its firmware and the border router you used. -->

## Checklist

- [ ] `just check` passes: every linter, LumenKit's tests, and an unsigned build
- [ ] `just test-ui` passes, if the UI changed
- [ ] New user-facing strings are in the String Catalogs, and `just localizations ru` passes
- [ ] The README is updated if behavior, requirements, or shortcuts changed
