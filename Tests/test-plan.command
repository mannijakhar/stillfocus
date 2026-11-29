#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .build/plan-tests
python3 - <<'PY'
from pathlib import Path
source=Path('Source/main.swift').read_text().split('// MARK: - Start the app')[0]
Path('.build/plan-tests/main.swift').write_text(source+'\n'+Path('Tests/PlanScenarios.swift').read_text())
PY
xcrun swiftc Source/Shared/*.swift Source/Notion/*.swift .build/plan-tests/main.swift -module-cache-path .build/cache -framework Cocoa -framework SwiftUI -framework Charts -o .build/plan-tests/run
.build/plan-tests/run
