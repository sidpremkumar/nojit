# The Swift files of the menu, Steam sign-in and Steam Cloud: from this repo and from Madeira. $M = Madeira's app folder, $MENU = this folder
SW=$M/SwiftSteam
SWIFT_FILES=("$MENU"/*.swift "$MENU/../steam/SteamGate.swift" "$M"/{SteamCloud,SteamKeyValues,ExternalStorage}.swift "$SW"/{SteamSignIn,SteamSignInView}.swift
  "$SW"/Auth/*.swift "$SW"/Core/*.swift "$SW"/Proto/*.swift "$SW"/Helpers/*.swift "$SW"/Library/*.swift)
