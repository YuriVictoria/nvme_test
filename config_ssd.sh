#!/usr/bin/env bash
set -euo pipefail

DISKS=("/dev/nvme0n1" "/dev/nvme1n1")
MOUNTS=("/mnt/disk0" "/mnt/disk1")
TARGET_USER="${SUDO_USER:-$USER}"

# 1. Desmontar partições ativas (se houver)
for disk in "${DISKS[@]}"; do
  sudo umount "${disk}"p* 2>/dev/null || true
done

# 2. Apagar assinaturas antigas (primeiro partições, depois o disco raiz)
for disk in "${DISKS[@]}"; do
  sudo wipefs -a "${disk}"p* 2>/dev/null || true
  sudo wipefs -a "$disk"
done

# 3. Detectar o LBAF exato de 4096 bytes (sem metadados) e formatar
for i in "${!DISKS[@]}"; do
  disk="${DISKS[$i]}"
  ctrl="/dev/nvme${i}"

  lbaf=$(sudo nvme id-ns "$disk" -H | awk '/LBA Format/ && /Data Size: 4096 bytes/ && /Metadata Size: 0[[:space:]]+bytes/ {print $3; exit}')

  if [[ ! "$lbaf" =~ ^[0-9]+$ ]]; then
    echo "Erro: formato LBA de 4096 bytes não encontrado em $disk"
    exit 1
  fi

  echo "Formatando $disk com --lbaf=$lbaf (4 KiB)..."
  sudo nvme format "$disk" --lbaf="$lbaf" --ses=1
  sudo nvme ns-rescan "$ctrl"
done

# 4. Criar partição GPT de 100% e aguardar o kernel reconhecer
for disk in "${DISKS[@]}"; do
  sudo parted -s "$disk" mklabel gpt mkpart primary xfs 0% 100%
done
sudo partprobe "${DISKS[@]}"
sudo udevadm settle

# 5. Formatar em XFS e montar
for i in "${!DISKS[@]}"; do
  part="${DISKS[$i]}p1"
  mnt="${MOUNTS[$i]}"

  sudo mkfs.xfs -f "$part"
  sudo mkdir -p "$mnt"
  sudo mount "$part" "$mnt"
  sudo chown -R "$TARGET_USER:$TARGET_USER" "$mnt"
done

echo "Concluído."
