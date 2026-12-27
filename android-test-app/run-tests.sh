#!/bin/bash
# JVM unit tests for the parts with no Android in them: the measurement core (measure/src) and the app's pure
# helpers (app/src/.../pure). Usage: run-tests.sh   (no emulator, no Gradle; JUnit 4 from $TESTAPP_ROOT/jars)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
work="$TESTAPP_OUT/jvm-tests"; rm -rf "$work"; mkdir -p "$work"
src=$(find "$HERE/measure/src" "$HERE/app/pure" -name '*.kt' 2>/dev/null)
tests=$(find "$HERE/measure/test" "$HERE/app/test" -name '*.kt' 2>/dev/null)
kotlinc_ -cp "$KOTLIN_STDLIB:$JUNIT_JARS" -d "$work" $src $tests
classes=$(cd "$work" && find . -name '*Test.class' | sed 's|^\./||; s|\.class$||; s|/|.|g' | sort)
"$JAVA_HOME/bin/java" -cp "$work:$KOTLIN_STDLIB:$JUNIT_JARS" org.junit.runner.JUnitCore $classes
