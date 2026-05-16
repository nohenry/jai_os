
$env.PATH ++= [`C:\Program Files\qemu`]

qemu-system-x86_64 -machine q35 -smp 2 -no-reboot -s -S -D misc/qemu.log -d int -m 1024M -serial stdio -bios ./misc/ovmf-x64/OVMF_CODE-pure-efi.fd  -drive file=kernel.iso,index=1,media=cdrom -drive file=misc/ovmf-x64/UefiShell.iso,index=2,media=cdrom
