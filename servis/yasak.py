"""Paşam ve başlattığı ajanlar için kapalı komutlar (sert yasak, istemle aşılamaz)."""
YASAK_KOMUTLAR = [f"Bash({k}:*)" for k in (
    "sudo", "su", "rm -rf", "rm -fr", "rm -r", "rm -R", "rmdir", "diskutil", "dd", "mkfs", "newfs_apfs", "fdisk",
    "shutdown", "reboot", "halt", "csrutil", "nvram", "spctl", "security", "pmset",
    "defaults delete", "git push --force", "git push -f", "git reset --hard", "git clean", "chmod -R", "chown",
    "srm", "killall")]
