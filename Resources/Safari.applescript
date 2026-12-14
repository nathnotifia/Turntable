on fetchplayer(probe, operation)
    if probe is "test" then return operation
    set hasTrack to false
    set idleOnly to true
    set snapshotText to "idle"
    set foundTab to false
    set playingNow to false
    with timeout of 7 seconds
        tell application "/Applications/Safari.app"
            repeat with win in windows
                set musicTabs to (every tab of win whose URL starts with "https://music.youtube.com/")
                repeat with musicTab in musicTabs
                    if not foundTab then
                        set chosenWindow to contents of win
                        set chosenTab to contents of musicTab
                        set foundTab to true
                    end if
                    set answer to do JavaScript probe in musicTab
                    if answer is not missing value and answer is not "" then
                        set playingNow to answer starts with "P"
                        if not hasTrack or playingNow or (idleOnly and answer starts with "S") then
                            set idleOnly to answer starts with "I"
                            set chosenWindow to contents of win
                            set chosenTab to contents of musicTab
                            set hasTrack to true
                            set snapshotText to text 2 thru -1 of answer
                        end if
                        if playingNow then exit repeat
                    end if
                end repeat
                if playingNow then exit repeat
            end repeat
            if not foundTab then return "noTab"
            if operation is "focus" then
                set current tab of chosenWindow to chosenTab
                set minimized of chosenWindow to false
                set index of chosenWindow to 1
                activate
            else if operation is not "" and hasTrack then
                return do JavaScript operation in chosenTab
            end if
            return snapshotText
        end tell
    end timeout
end fetchplayer
