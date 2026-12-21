/* Start the Python backend with the debugger transport's inherited pipes. */
#include <process.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "--help") == 0) {
        puts("mock lldb-dap");
        return 0;
    }

    const wchar_t *python = _wgetenv(L"K_MOCK_DAP_PYTHON");
    const wchar_t *script = _wgetenv(L"K_MOCK_DAP_SCRIPT");
    if (!python || !script) return 125;

    size_t len = wcslen(script);
    wchar_t *quoted = malloc((len + 3) * sizeof(*quoted));
    if (!quoted) return 125;
    quoted[0] = L'"';
    wmemcpy(quoted + 1, script, len);
    quoted[len + 1] = L'"';
    quoted[len + 2] = L'\0';

    const wchar_t *child_argv[] = {L"python", quoted, NULL};
    int code = (int)_wspawnv(_P_WAIT, python, child_argv);
    free(quoted);
    return code;
}
