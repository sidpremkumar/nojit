# The Swift files of the menu, Steam sign-in and Steam Cloud: from this repo and from Madeira. $M = Madeira's app folder, $MENU = this folder
# The game's names and paths reach them as GameConfig (a file made from games/$GAME/game.env, written again only when it changes).
source "$MENU/../game.sh.inc" && game_config_swift || { echo "the game's settings could not be read" >&2; exit 1; }
SW=$M/SwiftSteam
SWIFT_FILES=("$MENU"/*.swift "$GAME_CONFIG_SWIFT" "$MENU/../steam/SteamGate.swift" "$M"/{SteamCloud,SteamKeyValues,ExternalStorage}.swift "$SW"/{SteamSignIn,SteamSignInView}.swift
  "$SW"/Auth/*.swift "$SW"/Core/*.swift "$SW"/Proto/*.swift "$SW"/Helpers/*.swift "$SW"/Library/*.swift)
