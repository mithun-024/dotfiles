function fish_greeting
    if command -q pokemon-colorscripts; and command -q fastfetch
        pokemon-colorscripts -r --no-title | fastfetch --file-raw - --logo-padding-left 2 --logo-padding-right 3
    else if command -q pokemon-colorscripts
        pokemon-colorscripts -r --no-title
    else if command -q fastfetch
        fastfetch --key-padding-left 5
    end
end
