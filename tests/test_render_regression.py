"""Regression tests for golden rendered outputs, determinism, and compose manifests."""

import json
import sys
import tempfile
import unittest
from pathlib import Path

import yaml

from tests.common import constant as test_constants

if str(test_constants.RENDER_MODULE_DIRECTORY) not in sys.path:
    sys.path.insert(0, str(test_constants.RENDER_MODULE_DIRECTORY))

import render
import render_constants


def render_example_to_directory(output_directory: Path) -> dict[str, bytes]:
    """Render config.example into output_directory and return relative path -> bytes."""
    exit_code = render.main(
        [
            test_constants.RENDER_CONFIG_FLAG,
            str(test_constants.RENDER_EXAMPLE_CONFIG_DIRECTORY),
            test_constants.RENDER_OUTPUT_FLAG,
            str(output_directory),
        ]
    )
    if exit_code != 0:
        raise AssertionError(f"render.main returned {exit_code}")

    rendered_files: dict[str, bytes] = {}
    for file_path in sorted(output_directory.rglob("*")):
        if not file_path.is_file():
            continue
        relative_path = file_path.relative_to(output_directory).as_posix()
        rendered_files[relative_path] = file_path.read_bytes()
    return rendered_files


class RenderRegressionTests(unittest.TestCase):
    """Verify rendered output manifest stability, determinism, and compose syntax."""

    def test_example_config_renders_exact_golden_file_set(self):
        """Catch unintended additions, removals, or malformed structured renders."""
        with tempfile.TemporaryDirectory() as temporary_directory:
            rendered = render_example_to_directory(Path(temporary_directory) / "out")

        self.assertEqual(
            tuple(sorted(rendered)),
            test_constants.EXPECTED_EXAMPLE_RENDERED_FILES,
        )
        for relative_path, payload in rendered.items():
            self.assertGreater(len(payload), 0, f"rendered file is empty: {relative_path}")
            text = payload.decode(render_constants.UTF8_ENCODING)
            suffix = Path(relative_path).suffix
            if suffix in test_constants.YAML_EXTENSIONS:
                parsed = yaml.safe_load(text)
                self.assertIsNotNone(parsed, f"rendered YAML parsed to None: {relative_path}")
            elif suffix == test_constants.JSON_EXTENSION:
                parsed = json.loads(text)
                self.assertIsNotNone(parsed, f"rendered JSON parsed to None: {relative_path}")

    def test_example_config_render_is_deterministic(self):
        """Two independent renders of config.example must produce byte-identical files."""
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            first_render = render_example_to_directory(root / "first")
            second_render = render_example_to_directory(root / "second")

        self.assertEqual(first_render, second_render)

    def test_platform_compose_files_parse_with_services(self):
        """Every compose manifest under platform/ must parse with a non-empty services map."""
        discovered = tuple(
            sorted(
                file_path.relative_to(test_constants.REPOSITORY_ROOT).as_posix()
                for file_path in test_constants.PLATFORM_DIRECTORY.rglob(
                    test_constants.COMPOSE_FILE_GLOB
                )
                if file_path.is_file()
            )
        )
        self.assertEqual(discovered, test_constants.EXPECTED_PLATFORM_COMPOSE_FILES)

        for relative_path in discovered:
            file_path = test_constants.REPOSITORY_ROOT / relative_path
            parsed = yaml.safe_load(file_path.read_text(encoding=render_constants.UTF8_ENCODING))
            self.assertIsInstance(parsed, dict, relative_path)
            services = parsed.get(test_constants.COMPOSE_SERVICES_KEY)
            self.assertIsInstance(services, dict, relative_path)
            self.assertGreater(len(services), 0, relative_path)


if __name__ == "__main__":
    unittest.main()
