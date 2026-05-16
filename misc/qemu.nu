let gpu_type = 'qxl'
let display_type = 'sdl'

# $env.PATH ++= [`C:\Program Files\qemu`]
$env.PATH ++= [`D:/dev/repos/qemu/build`]

let common_flags = '-machine q35 -smp 2 -no-reboot -D misc/qemu.log -m 1024M -s -drive file=kernel.iso,index=1,media=cdrom -device virtio-tablet-pci' | split row ' '
let bios_flags = '-bios ./misc/ovmf-x64/OVMF_CODE-pure-efi.fd -drive file=misc/ovmf-x64/UefiShell.iso,index=2,media=cdrom' | split row ' '
let gpu_flags = match $gpu_type {
    'qxl' => '-device qxl-vga,guestdebug=1,debug=1',
    'virtio' => '-device virtio-vga'
} | split row ' '
let display_flags = match $display_type {
    'sdl' => '-display sdl',
    'gtk' => '-display gtk'
} | split row ' '

# print ...$common_flags ...$bios_flags ...$gpu_flags ...$display_flags

# job spawn { code --open-url "vscode://vadimcn.vscode-lldb/launch?name=KernelDebugCodelldb" }
qemu-system-x86_64 ...$common_flags ...$bios_flags ...$gpu_flags ...$display_flags -d int,guest_errors -serial stdio 
# qemu-system-x86_64 ...$common_flags ...$bios_flags ...$gpu_flags ...$display_flags -d int,guest_errors -monitor stdio 
# qemu-system-x86_64 --version

#qemu-system-x86_64 ...$common_flags ...$bios_flags ...$gpu_flags ...$display_flags -d int,guest_errors -monitor stdio

#qemu-system-x86_64 ...$common_flags ...$bios_flags -spice port=5900,addr=127.0.0.1,disable-ticketing=on -d int,guest_errors -serial stdio -device qxl-vga,guestdebug=1,debug=1