"""Paşam ve başlattığı ajanlar için kapalı komutlar (sert yasak, istemle aşılamaz)."""
YASAK_KOMUTLAR = [f"Bash({k}:*)" for k in (
    "sudo", "su", "rm -rf", "rm -fr", "rm -r", "rm -R", "rmdir", "diskutil", "dd", "mkfs", "newfs_apfs", "fdisk",
    "shutdown", "reboot", "halt", "csrutil", "nvram", "spctl", "security", "pmset",
    "defaults delete", "git push --force", "git push -f", "git reset --hard", "git clean", "chmod -R", "chown",
    "srm", "killall")]
# Windows (Git Bash ve PowerShell): disk/sistem bozan ve toplu silen komutlar
YASAK_KOMUTLAR += [f"{arac}({k}:*)" for arac in ("Bash", "PowerShell") for k in (
    "format", "diskpart", "bcdedit", "reg delete", "rd /s", "rmdir /s", "del /s", "del /q", "erase /s",
    "Remove-Item", "Format-Volume", "Clear-Disk", "Initialize-Disk", "Stop-Computer", "Restart-Computer",
    "takeown", "icacls", "cipher /w", "vssadmin", "wbadmin", "sdelete", "taskkill /f", "Set-ExecutionPolicy",
    "powershell -c Remove-Item", "powershell -Command Remove-Item")]
