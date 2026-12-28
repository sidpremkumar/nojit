# One game's settings, for every script: source aot/game.sh.inc || exit 1
#   GAME=<id> picks the folder games/<id>/ (default: palworld). It reads games/<id>/game.env and,
#   when there, games/<id>/test.env, works out the paths that follow from them and exports it all.
# A new game: cp -r games/_template games/<id>, fill in game.env, then GAME=<id> bash aot/ios/game.sh
# (docs/adding-a-game.md). Every key is explained in games/_template/game.env.
_game_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export GAME=${GAME:-palworld}
if [ "$GAME" = _template ]; then
  echo "GAME=_template: that folder is the pattern, not a game. Copy it: cp -r games/_template games/<id>, then GAME=<id>." >&2
  return 1 2>/dev/null || exit 1
fi
if [ ! -f "$_game_root/games/$GAME/game.env" ]; then
  echo "GAME=$GAME: there is no games/$GAME/game.env. Copy games/_template to games/$GAME and fill it in (docs/adding-a-game.md)." >&2
  return 1 2>/dev/null || exit 1
fi
# Nothing is carried over from another game's settings.
unset GAME_ID GAME_NAME STEAM_APP_ID GAME_DIR GAME_EXE EXE_NAME GAME_ICON_EXE SAVE_DIR CONFIG_DIR SAVEGAME_DIR SLOTS_FILE SLOTS_SKIP \
  DEFAULT_CVARS SCREEN_W SCREEN_H MESH_PIXELS THREAD_QOS GAME_ARGS DLL_OVERRIDES REFUSE_DISCORD EXTRA_DLLS EXTRA_DLL_DIR CLOUD_STATE_DIR \
  GAME_BUILD GAME_BUILD_SIM GAME_ART GAME_STARTS GAME_X64STARTS GAME_X64CACHE TEST_WORLD PLAY_GOAL
set -a
GAME_FOLDER="$_game_root/games/$GAME"
source "$GAME_FOLDER/game.env"
[ ! -f "$GAME_FOLDER/test.env" ] || source "$GAME_FOLDER/test.env"
for _game_key in GAME_NAME STEAM_APP_ID GAME_DIR GAME_EXE; do
  [ -n "${!_game_key:-}" ] || { set +a; echo "games/$GAME/game.env: $_game_key is not set" >&2; return 1 2>/dev/null || exit 1; }
done
GAME_ID=${GAME_ID:-$GAME}
EXE_NAME=${EXE_NAME:-${GAME_EXE##*/}}
GAME_ICON_EXE=${GAME_ICON_EXE:-$GAME_EXE}
SAVE_DIR=${SAVE_DIR:-}
CONFIG_DIR=${CONFIG_DIR:-$SAVE_DIR/Config/Windows}
SAVEGAME_DIR=${SAVEGAME_DIR:-$SAVE_DIR/SaveGames}
SLOTS_FILE=${SLOTS_FILE:-games/$GAME/x64slots.json}
case $SLOTS_FILE in /*) ;; *) SLOTS_FILE="$_game_root/$SLOTS_FILE";; esac
SLOTS_SKIP=${SLOTS_SKIP:-}
DEFAULT_CVARS=${DEFAULT_CVARS:-}
SCREEN_W=${SCREEN_W:-960}
SCREEN_H=${SCREEN_H:-540}
MESH_PIXELS=${MESH_PIXELS:-}
THREAD_QOS=${THREAD_QOS:-}
GAME_ARGS=${GAME_ARGS:-}
DLL_OVERRIDES=${DLL_OVERRIDES:-}
REFUSE_DISCORD=${REFUSE_DISCORD:-0}
EXTRA_DLLS=${EXTRA_DLLS:-}
EXTRA_DLL_DIR=${EXTRA_DLL_DIR:-}
CLOUD_STATE_DIR=${CLOUD_STATE_DIR:-$GAME_ID}
# Where builds go, from the repository's top folder.
GAME_BUILD=${GAME_BUILD:-build/$GAME_ID/phone}
GAME_BUILD_SIM=${GAME_BUILD_SIM:-build/$GAME_ID/sim}
GAME_ART=${GAME_ART:-build/$GAME_ID/art}
GAME_STARTS=${GAME_STARTS:-build/$GAME_ID/starts.bin}
GAME_X64STARTS=${GAME_X64STARTS:-build/$GAME_ID/x64starts.bin}
GAME_X64CACHE=${GAME_X64CACHE:-build/$GAME_ID/x64}
TEST_WORLD=${TEST_WORLD:-}
PLAY_GOAL=${PLAY_GOAL:-}
# What follows from the keys. Paths ending in _REL start at the Windows C: drive (drive_c).
GAME_EXE_REL="Program Files (x86)/Steam/steamapps/common/$GAME_DIR/$GAME_EXE"
GAME_BIN_REL="${GAME_EXE_REL%/*}"
GAME_ICON_REL="Program Files (x86)/Steam/steamapps/common/$GAME_DIR/$GAME_ICON_EXE"
GAME_EXE_WIN="C:\\${GAME_EXE_REL//\//\\}"
GAME_CONFIG_SWIFT="$_game_root/build/steam/GameConfig.generated.swift"
set +a
unset _game_key

# Text inside a C or Swift "string".
_game_quote() { local s=${1//\\/\\\\}; printf '%s' "${s//\"/\\\"}"; }
# Writes what it reads to the file $1, and leaves the file alone when nothing changed (so nothing is rebuilt for it).
_game_write() { local t; t=$(mktemp); cat > "$t"; if cmp -s "$t" "$1"; then rm -f "$t"; else mkdir -p "$(dirname "$1")"; mv "$t" "$1"; fi; }

# game_config_h <file>: the game's values for aot/ios/gfx_app.mm.
game_config_h() {
  local suffix="\\$EXE_NAME"
  _game_write "$1" <<EOH
// Made from games/$GAME/game.env by aot/game.sh.inc. Do not edit: change game.env and build again.
#define GAME_NAME "$(_game_quote "$GAME_NAME")"
#define GAME_STEAM_APP_ID $STEAM_APP_ID
#define GAME_EXE_WIN "$(_game_quote "$GAME_EXE_WIN")"
#define GAME_EXE_REL "$(_game_quote "$GAME_EXE_REL")"
#define GAME_BIN_REL "$(_game_quote "$GAME_BIN_REL")"
#define GAME_EXE_SUFFIX "$(_game_quote "$suffix")"
#define GAME_ARGS "$(_game_quote "$GAME_ARGS")"
#define GAME_DLL_OVERRIDES "$(_game_quote "$DLL_OVERRIDES")"
#define GAME_REFUSE_DISCORD $REFUSE_DISCORD
#define GAME_SCREEN_W $SCREEN_W
#define GAME_SCREEN_H $SCREEN_H
#define GAME_DEFAULT_CVARS "$(_game_quote "$DEFAULT_CVARS")"
#define GAME_MESH_PIXELS "$(_game_quote "$MESH_PIXELS")"
#define GAME_THREAD_QOS "$(_game_quote "$THREAD_QOS")"
EOH
}

# game_config_swift: the game's values for the menu (aot/menu/*.swift), into $GAME_CONFIG_SWIFT.
game_config_swift() {
  local w worlds=""
  for w in $TEST_WORLD; do worlds="$worlds${worlds:+, }\"$(_game_quote "$w")\""; done
  _game_write "$GAME_CONFIG_SWIFT" <<EOS
// Made from games/$GAME/game.env and test.env by aot/game.sh.inc. Do not edit: change them and build again.
enum GameConfig {
    static let id = "$(_game_quote "$GAME_ID")"
    static let name = "$(_game_quote "$GAME_NAME")"
    static let steamAppID = $STEAM_APP_ID
    /// The game's folder under steamapps/common.
    static let installFolder = "$(_game_quote "$GAME_DIR")"
    /// The program, from the C: drive.
    static let exePath = "$(_game_quote "$GAME_EXE_REL")"
    /// The settings files' folder, from C:\\users\\mobile.
    static let configFolder = "$(_game_quote "$CONFIG_DIR")"
    /// The app's own folder (in Application Support) for what it remembers about Steam Cloud.
    static let cloudStateFolder = "$(_game_quote "$CLOUD_STATE_DIR")"
    /// Worlds of the speed tests: they never go to Steam Cloud.
    static let testWorlds: [String] = [$worlds]
    static let screenW = $SCREEN_W, screenH = $SCREEN_H
}
EOS
}
