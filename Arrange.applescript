tell application "Finder"
    if not frontmost then return
    if (count of Finder windows) is 0 then return
    set wid to id of front Finder window
    set w to Finder window id wid
    if not (visible of w) or (collapsed of w) then return
    set dest to target of w
    set originalURL to URL of dest
    if originalURL is missing value then return
    update dest
    if not frontmost or (id of front Finder window is not wid) then return
    if (URL of (target of w)) is not originalURL then return
    set oldView to current view of w
    try
        if oldView is not icon view then set current view of w to icon view
        set oldArrangement to arrangement of icon view options of w
        set arrangement of icon view options of w to not arranged
        clean up w by name
        set arrangement of icon view options of w to snap to grid
    on error msg number n
        try
            set arrangement of icon view options of w to oldArrangement
        end try
        try
            set current view of w to oldView
        end try
        error msg number n
    end try
end tell
