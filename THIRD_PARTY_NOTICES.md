# Componentes de terceros

El repositorio distribuye las fuentes de ZiFind. Las bibliotecas y herramientas de la tabla se obtienen por separado.

| Componente | Uso | Referencia |
|---|---|---|
| Zig 0.16.0 | Compilador y biblioteca estándar | [Proyecto Zig](https://ziglang.org/) |
| SQLite | Base de datos local, transacciones y recuperación | [SQLite](https://sqlite.org/copyright.html) |
| ncursesw y libtinfo | Terminal, teclado y caracteres anchos | [ncurses](https://invisible-island.net/ncurses/ncurses-license.html) |
| libc y cabeceras de Linux | Archivos, tiempos, eventos y procesos | [glibc](https://www.gnu.org/software/libc/) |
| sudo y chattr | Autenticación y atributo de solo anexado | [sudo](https://www.sudo.ws/) y [e2fsprogs](https://e2fsprogs.sourceforge.net/) |
| Archivos de GNOME | Selección del resultado con Nautilus | [GNOME Files](https://apps.gnome.org/Nautilus/) |
| GNU Make, pkg-config y Python 3 | Compilación, pruebas y mediciones | [Make](https://www.gnu.org/software/make/), [pkg-config](https://www.freedesktop.org/wiki/Software/pkg-config/) y [Python](https://www.python.org/) |

La integración continua usa [actions/checkout](https://github.com/actions/checkout) y [mlugg/setup-zig](https://github.com/mlugg/setup-zig). Las insignias del README se sirven desde [Shields.io](https://shields.io/). Cada componente conserva sus condiciones de uso.
