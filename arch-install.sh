#!/usr/bin/env bash
# Автоустановка Arch Linux на /dev/sda: XFCE4 + SDDM + NetworkManager
# ВНИМАНИЕ: диск будет полностью стёрт! Запускать из live-ISO от root.
set -euo pipefail

# ====== НАСТРОЙКИ ======
DISK=/dev/sda
HOSTNAME=archvm
USERNAME=artem
PASSWORD=123321        # пароль и для root, и для пользователя
TZ=Asia/Omsk
# ========================

echo ">>> Синхронизация времени"
timedatectl set-ntp true || true

if [ -d /sys/firmware/efi ]; then UEFI=1; else UEFI=0; fi
echo ">>> Режим загрузки: $([ $UEFI = 1 ] && echo UEFI || echo BIOS)"

echo ">>> Разметка $DISK"
umount -R /mnt 2>/dev/null || true
wipefs -af "$DISK"

if [ $UEFI = 1 ]; then
  sfdisk "$DISK" <<EOF
label: gpt
,1GiB,U
,,L
EOF
  sleep 2
  mkfs.fat -F32 "${DISK}1"
  mkfs.ext4 -F "${DISK}2"
  mount "${DISK}2" /mnt
  mount --mkdir "${DISK}1" /mnt/boot
else
  sfdisk "$DISK" <<EOF
label: dos
,,L,*
EOF
  sleep 2
  mkfs.ext4 -F "${DISK}1"
  mount "${DISK}1" /mnt
fi

echo ">>> Определение гостевых утилит для ВМ"
EXTRA=""
case "$(systemd-detect-virt || true)" in
  kvm|qemu) EXTRA="qemu-guest-agent spice-vdagent"; SVC="qemu-guest-agent" ;;
  oracle)   EXTRA="virtualbox-guest-utils";        SVC="vboxservice" ;;
  vmware)   EXTRA="open-vm-tools gtkmm3";          SVC="vmtoolsd" ;;
  *)        SVC="" ;;
esac

echo ">>> Установка пакетов (это долго)"
pacman -Sy --noconfirm archlinux-keyring
pacstrap -K /mnt base linux linux-firmware networkmanager grub efibootmgr \
  sudo nano xorg-server xfce4 xfce4-goodies sddm noto-fonts ttf-dejavu $EXTRA

genfstab -U /mnt >> /mnt/etc/fstab

echo ">>> Настройка системы"
arch-chroot /mnt /bin/bash <<CHROOT
set -e
ln -sf /usr/share/zoneinfo/$TZ /etc/localtime
hwclock --systohc

sed -i 's/^#en_US.UTF-8/en_US.UTF-8/; s/^#ru_RU.UTF-8/ru_RU.UTF-8/' /etc/locale.gen
locale-gen
echo "LANG=ru_RU.UTF-8" > /etc/locale.conf
printf "KEYMAP=ru\nFONT=cyr-sun16\n" > /etc/vconsole.conf
echo "$HOSTNAME" > /etc/hostname

# Раскладка в XFCE/SDDM: us + ru, переключение Alt+Shift
mkdir -p /etc/X11/xorg.conf.d
cat > /etc/X11/xorg.conf.d/00-keyboard.conf <<KBD
Section "InputClass"
    Identifier "keyboard"
    MatchIsKeyboard "on"
    Option "XkbLayout" "us,ru"
    Option "XkbOptions" "grp:alt_shift_toggle"
EndSection
KBD

echo "root:$PASSWORD" | chpasswd
useradd -m -G wheel -s /bin/bash $USERNAME
echo "$USERNAME:$PASSWORD" | chpasswd
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

systemctl enable NetworkManager
systemctl enable sddm
[ -n "$SVC" ] && systemctl enable $SVC || true

if [ $UEFI = 1 ]; then
  grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB --removable
else
  grub-install --target=i386-pc $DISK
fi
grub-mkconfig -o /boot/grub/grub.cfg
CHROOT

echo ">>> Готово. Перезагрузка через 5 секунд (выньте ISO)"
sleep 5
umount -R /mnt
reboot
