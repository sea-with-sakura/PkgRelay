import subprocess
from base64 import urlsafe_b64encode
from pathlib import Path

import pytest


SCRIPT = Path(__file__).parents[1] / "client" / "pip-wrapper.sh"


def source_wrapper(url: str, client_id: str = "a" * 32) -> dict[str, str]:
    command = f'''\
PKGRELAY_URL="{url}"
PKGRELAY_CLIENT_ID="{client_id}"
PKGRELAY_CLIENT_DIR="/nonexistent"
unset PIP_INDEX_URL PIP_NO_CACHE_DIR PIP_TRUSTED_HOST
source "{SCRIPT}"
printf 'index=%s\\nno_cache=%s\\ntrusted=%s\\n' \\
  "${{PIP_INDEX_URL:-}}" "${{PIP_NO_CACHE_DIR:-}}" "${{PIP_TRUSTED_HOST:-}}"
'''
    result = subprocess.run(
        ["bash", "-c", command], capture_output=True, text=True, check=True
    )
    return dict(line.split("=", 1) for line in result.stdout.splitlines())


def test_sourcing_wrapper_preserves_pip_environment():
    values = source_wrapper("http://gateway.test:45612")

    assert values == {"index": "", "no_cache": "", "trusted": ""}


def test_https_gateway_also_preserves_pip_environment():
    values = source_wrapper("https://gateway.test")

    assert values == {"index": "", "no_cache": "", "trusted": ""}


def run_wrapped_command(tmp_path: Path, *args: str, update_status: int = 0):
    bin_dir = tmp_path / "selected environment"
    bin_dir.mkdir()
    for name in ("pip", "pip3", "python", "python3"):
        executable = bin_dir / name
        executable.write_text('#!/bin/bash\nprintf "%s\\n" "$0" "$@"\n')
        executable.chmod(0o755)

    return subprocess.run(
        ["bash", "-c", '''
PKGRELAY_URL=http://gateway.test:45612
PKGRELAY_CLIENT_DIR=/nonexistent
PKGRELAY_CLIENT_ID=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
source "$1"
export PATH="$2:$PATH"
update_status=$3
shift 3
_pkgrelay_check_client_update() { echo "checked version" >&2; return "$update_status"; }
"$@"
''', "bash", str(SCRIPT), str(bin_dir), str(update_status), *args],
        capture_output=True,
        text=True,
    )


@pytest.mark.parametrize("executable", ["pip", "pip3", "python", "python3"])
def test_wrapped_pip_uses_selected_environment_and_default_gateway(tmp_path, executable):
    module_args = ["-m", "pip"] if executable.startswith("python") else []
    result = run_wrapped_command(tmp_path, executable, *module_args, "install", "demo")

    assert result.returncode == 0
    assert result.stderr == "checked version\n"
    assert result.stdout.splitlines() == [
        str(tmp_path / "selected environment" / executable), *module_args, "install", "demo",
        "--index-url", "http://gateway.test:45612/client/" + "a" * 32 + "/get/pypi/pypi/simple",
        "--no-cache-dir", "--trusted-host", "gateway.test",
    ]


def test_python_module_pip_rewrites_explicit_index(tmp_path):
    url = "https://download.pytorch.org/whl/cu128"
    token = urlsafe_b64encode(url.encode()).decode().rstrip("=")
    result = run_wrapped_command(tmp_path, "python3", "-m", "pip", "download", "torch", "-i", url)

    assert result.returncode == 0
    assert result.stdout.splitlines()[1:] == [
        "-m", "pip", "download", "torch", "-i",
        f"http://gateway.test:45612/client/{'a' * 32}/get/pypi/external/{token}/simple",
        "--no-cache-dir", "--trusted-host", "gateway.test",
    ]


def test_version_check_can_block_python_module_pip(tmp_path):
    result = run_wrapped_command(tmp_path, "python", "-m", "pip", "install", "demo", update_status=42)

    assert result.returncode == 42
    assert result.stdout == ""
    assert result.stderr == "checked version\n"


def test_other_python_modules_skip_the_wrapper(tmp_path):
    result = run_wrapped_command(tmp_path, "python3", "-m", "http.server", "8080", update_status=42)

    assert result.returncode == 0
    assert result.stdout.splitlines() == [
        str(tmp_path / "selected environment" / "python3"), "-m", "http.server", "8080",
    ]
    assert result.stderr == ""
