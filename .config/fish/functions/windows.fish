function windows --description 'Reboot into Windows (one-time)'
    set -l id (efibootmgr | string match -rg '^Boot([0-9A-F]{4})\* Windows Boot Manager')
    or begin
        echo "Windows Boot Manager entry not found"
        return 1
    end
    sudo efibootmgr --bootnext $id >/dev/null && systemctl reboot
end
