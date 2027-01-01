# SpaceAPI contract tests

The project does not currently contain an Xcode test target. The Foundation-only
contract harness can be compiled and run from the repository root with:

```sh
swiftc -swift-version 5 \
    DesktopRenamer/Services/API/Contract/Definitions.swift \
    DesktopRenamer/Services/API/Contract/JSONTypes.swift \
    DesktopRenamer/Services/API/Contract/Validation.swift \
    DesktopRenamer/Services/API/Contract/Codec.swift \
    DesktopRenamer/Services/API/SpaceAPI/LegacyFormat.swift \
    Tests/SpaceAPIContractTests.swift \
    -o /tmp/DesktopRenamerSpaceAPIContractTests
/tmp/DesktopRenamerSpaceAPIContractTests
```

The Foundation-only space identity behavior tests can be compiled and run with:

```sh
swiftc -swift-version 5 \
    DesktopRenamer/Models/DesktopSpace.swift \
    Tests/SpaceAPIIdentityTests.swift \
    -o /tmp/DesktopRenamerSpaceAPIIdentityTests
/tmp/DesktopRenamerSpaceAPIIdentityTests
```

The Foundation-only custom display-order sequence tests can be compiled and run with:

```sh
swiftc -swift-version 5 \
    DesktopRenamer/Services/Space/CustomDisplayOrderSequence.swift \
    Tests/CustomDisplayOrderSequenceTests.swift \
    -o /tmp/DesktopRenamerCustomDisplayOrderSequenceTests
/tmp/DesktopRenamerCustomDisplayOrderSequenceTests
```

The Foundation-only Space creation verification tests exercise snapshot parsing
and confirmation without creating a desktop on the host:

```sh
swiftc -swift-version 5 \
    DesktopRenamer/Services/Space/SpaceCreationVerification.swift \
    Tests/SpaceCreationVerificationTests.swift \
    -o /tmp/DesktopRenamerSpaceCreationTests
/tmp/DesktopRenamerSpaceCreationTests
```

The preview-anchor ordering tests check that binding and ordering occur only
on the preview's current Space, including simulated Space changes:

```sh
swiftc -swift-version 5 \
    DesktopRenamer/Services/Space/SpaceLabelManager/Windows/PreviewAnchorOrdering.swift \
    Tests/PreviewAnchorOrderingTests.swift \
    -o /tmp/DesktopRenamerPreviewAnchorOrderingTests
/tmp/DesktopRenamerPreviewAnchorOrderingTests
```
