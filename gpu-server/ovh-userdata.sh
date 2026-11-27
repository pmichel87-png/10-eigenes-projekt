#!/bin/bash
# OVH Nachinstallationsskript: richtet die KI automatisch ein (Fortschritt: /var/log/gpu-setup.log)
ufw allow 22/tcp; ufw --force enable
mkdir -p /opt/setup
cat > /opt/setup/setup.sh <<'SETUPEOF'
#!/usr/bin/env bash
# Richtet auf einem frischen Ubuntu-GPU-Server (z. B. Telekom T Cloud Public, p5s)
# ein offenes Sprachmodell mit vLLM ein. OpenAI-kompatible Schnittstelle,
# nur auf 127.0.0.1 erreichbar (Zugriff per SSH-Tunnel) und mit API-Schlüssel.
#
# Aufruf auf dem Server:
#   sudo bash setup.sh                  # Schnellstart: Mistral Small 24B
#   sudo MODELL=gross bash setup.sh     # 72B-Modell in FP8 (2x H100 empfohlen)
#   sudo MODELL=llama HF_TOKEN=... bash setup.sh   # Llama 3.3 70B (Freigabe auf Hugging Face nötig)
#   sudo MODELL=<huggingface-name> bash setup.sh   # beliebiges anderes Modell
#
# Datenschutz: vLLM speichert keine Anfragen. Anfrage-Inhalte und Zugriffs-Logs
# werden ausdrücklich nicht protokolliert. Nur synthetische Testdaten verwenden.

set -euo pipefail

MODELL="${MODELL:-klein}"
PORT="${PORT:-8000}"
NAME_FUER_APP="gutachten-modell"   # Name, unter dem die App das Modell anspricht
NUTZER="vllm"
BASIS="/opt/vllm"

info()   { echo -e "\n\033[1;34m==> $*\033[0m"; }
fehler() { echo -e "\n\033[1;31mFEHLER: $*\033[0m" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || fehler "Bitte mit sudo starten: sudo bash setup.sh"

# ---------------------------------------------------------------------------
info "1/6 GPU und Treiber prüfen"
if ! command -v nvidia-smi >/dev/null 2>&1 || ! nvidia-smi >/dev/null 2>&1; then
  echo "Kein funktionierender NVIDIA-Treiber gefunden."
  echo "Ich installiere ihn jetzt. Danach ist ein Neustart nötig."
  apt-get update -y
  apt-get install -y ubuntu-drivers-common
  ubuntu-drivers install --gpgpu || ubuntu-drivers autoinstall
  echo
  echo "Treiber installiert. Bitte jetzt neu starten:  sudo reboot"
  echo "Danach wieder verbinden und 'sudo bash setup.sh' erneut ausführen."
  exit 0
fi
nvidia-smi --query-gpu=index,name,memory.total,driver_version --format=csv
ANZAHL_GPUS="$(nvidia-smi -L | wc -l)"
echo "Gefundene GPUs: ${ANZAHL_GPUS}"

# ---------------------------------------------------------------------------
info "2/6 Modell auswählen"
EXTRA_ARGS=()
case "$MODELL" in
  klein)
    HF_MODELL="mistralai/Mistral-Small-3.2-24B-Instruct-2506"
    EXTRA_ARGS+=(--tokenizer-mode mistral --config-format mistral --load-format mistral)
    MAX_LAENGE=32768
    ;;
  gross)
    HF_MODELL="Qwen/Qwen2.5-72B-Instruct"
    EXTRA_ARGS+=(--quantization fp8)
    MAX_LAENGE=32768
    ;;
  llama)
    HF_MODELL="meta-llama/Llama-3.3-70B-Instruct"
    EXTRA_ARGS+=(--quantization fp8)
    MAX_LAENGE=32768
    [ -n "${HF_TOKEN:-}" ] || fehler "Für Llama wird HF_TOKEN gebraucht (Lizenz auf huggingface.co vorher akzeptieren)."
    ;;
  *)
    HF_MODELL="$MODELL"
    MAX_LAENGE="${MAX_LAENGE:-16384}"
    ;;
esac
echo "Modell: ${HF_MODELL}"
echo "Verteilt auf ${ANZAHL_GPUS} GPU(s), maximale Textlänge ${MAX_LAENGE} Token"

# ---------------------------------------------------------------------------
info "3/6 Systempakete und Benutzer"
apt-get update -y
apt-get install -y python3-venv python3-dev curl openssl
id "$NUTZER" >/dev/null 2>&1 || useradd --system --create-home --home-dir "$BASIS" --shell /usr/sbin/nologin "$NUTZER"
mkdir -p "$BASIS"
chown -R "$NUTZER:$NUTZER" "$BASIS"

# ---------------------------------------------------------------------------
info "4/6 vLLM installieren (dauert einige Minuten)"
if [ ! -x "$BASIS/venv/bin/vllm" ]; then
  sudo -u "$NUTZER" python3 -m venv "$BASIS/venv"
  sudo -u "$NUTZER" "$BASIS/venv/bin/pip" install --quiet --upgrade pip
  sudo -u "$NUTZER" "$BASIS/venv/bin/pip" install --quiet vllm
fi
sudo -u "$NUTZER" "$BASIS/venv/bin/python" -c "import vllm; print('vLLM-Version:', vllm.__version__)"

# Ältere vLLM-Versionen protokollieren Anfragen standardmäßig, neuere nicht.
LOG_ARGS=(--disable-uvicorn-access-log)
if sudo -u "$NUTZER" "$BASIS/venv/bin/vllm" serve --help=all 2>/dev/null | grep -q -- '--disable-log-requests'; then
  if ! sudo -u "$NUTZER" "$BASIS/venv/bin/vllm" serve --help=all 2>/dev/null | grep -q -- '--enable-log-requests'; then
    LOG_ARGS+=(--disable-log-requests)
  fi
fi

# ---------------------------------------------------------------------------
info "5/6 API-Schlüssel und Dienst einrichten"
SCHLUESSEL_DATEI="$BASIS/api-schluessel"
if [ ! -s "$SCHLUESSEL_DATEI" ]; then
  openssl rand -hex 32 > "$SCHLUESSEL_DATEI"
fi
chown "$NUTZER:$NUTZER" "$SCHLUESSEL_DATEI"
chmod 600 "$SCHLUESSEL_DATEI"

UMGEBUNG_DATEI="$BASIS/umgebung"
{
  echo "VLLM_API_KEY=$(cat "$SCHLUESSEL_DATEI")"
  echo "HF_HOME=$BASIS/hf-cache"
  echo "VLLM_NO_USAGE_STATS=1"
  echo "DO_NOT_TRACK=1"
  [ -n "${HF_TOKEN:-}" ] && echo "HF_TOKEN=${HF_TOKEN}"
} > "$UMGEBUNG_DATEI"
chown "$NUTZER:$NUTZER" "$UMGEBUNG_DATEI"
chmod 600 "$UMGEBUNG_DATEI"

cat > /etc/systemd/system/vllm.service <<EOF
[Unit]
Description=vLLM Sprachmodell (${HF_MODELL})
After=network-online.target
Wants=network-online.target

[Service]
User=${NUTZER}
Group=${NUTZER}
WorkingDirectory=${BASIS}
EnvironmentFile=${UMGEBUNG_DATEI}
ExecStart=${BASIS}/venv/bin/vllm serve ${HF_MODELL} \\
  --host 127.0.0.1 --port ${PORT} \\
  --served-model-name ${NAME_FUER_APP} \\
  --tensor-parallel-size ${ANZAHL_GPUS} \\
  --max-model-len ${MAX_LAENGE} \\
  --gpu-memory-utilization 0.90 \\
  ${EXTRA_ARGS[*]} ${LOG_ARGS[*]}
Restart=on-failure
RestartSec=10
TimeoutStartSec=3600

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable vllm.service >/dev/null
systemctl restart vllm.service

# ---------------------------------------------------------------------------
info "6/6 Modell wird geladen (beim ersten Mal 10 bis 40 Minuten)"
echo "Fortschritt in einem zweiten Fenster:  sudo journalctl -u vllm -f"
SCHLUESSEL="$(cat "$SCHLUESSEL_DATEI")"
for i in $(seq 1 240); do
  if curl -fsS -H "Authorization: Bearer ${SCHLUESSEL}" "http://127.0.0.1:${PORT}/v1/models" >/dev/null 2>&1; then
    echo
    echo "Die KI läuft."
    break
  fi
  if ! systemctl is-active --quiet vllm.service; then
    echo
    journalctl -u vllm --no-pager -n 40
    fehler "Der Dienst ist abgestürzt. Die letzten Zeilen stehen oben."
  fi
  printf "."
  sleep 15
done

curl -fsS -H "Authorization: Bearer ${SCHLUESSEL}" "http://127.0.0.1:${PORT}/v1/models" >/dev/null 2>&1 \
  || fehler "Nach 60 Minuten noch nicht bereit. Bitte 'sudo journalctl -u vllm -n 50' ansehen."

cat <<EOF

=====================================================================
 Fertig. Die KI läuft nur auf diesem Server (127.0.0.1:${PORT}).

 Auf deinem Laptop den Tunnel öffnen (Fenster offen lassen):
   ssh -i ~/.ssh/telekom_gpu -N -L ${PORT}:127.0.0.1:${PORT} $(logname 2>/dev/null || echo ubuntu)@<SERVER-IP>

 Dann in die .env der App eintragen (selbst, im Texteditor):
   KI_ZIEL=gpu
   GPU_URL=http://127.0.0.1:${PORT}/v1
   GPU_MODELL=${NAME_FUER_APP}
   GPU_SCHLUESSEL=<Schlüssel aus der nächsten Zeile>

 Schlüssel anzeigen:  sudo cat ${SCHLUESSEL_DATEI}

 Danach den Server nach dem Hackathon in der Konsole LÖSCHEN.
=====================================================================
EOF
SETUPEOF
cat > /opt/setup/start.sh <<'STARTEOF'
#!/bin/bash
if ! nvidia-smi >/dev/null 2>&1; then
  apt-get update -y && apt-get install -y ubuntu-drivers-common
  apt-get install -y nvidia-driver-570-server nvidia-utils-570-server || ubuntu-drivers install --gpgpu
  systemctl enable gpu-setup.service
  reboot; exit 0
fi
systemctl disable gpu-setup.service
bash /opt/setup/setup.sh
STARTEOF
cat > /etc/systemd/system/gpu-setup.service <<'SVCEOF'
[Unit]
Description=Einmalige GPU-KI-Einrichtung
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/bin/bash -c '/bin/bash /opt/setup/start.sh >> /var/log/gpu-setup.log 2>&1'
TimeoutStartSec=infinity
[Install]
WantedBy=multi-user.target
SVCEOF
systemctl daemon-reload
systemctl start --no-block gpu-setup.service
