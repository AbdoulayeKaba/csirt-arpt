#!/bin/sh
# Enregistre le serveur SMTP dans la préproduction et la production,
# puis autorise l'application à le joindre. Le mot de passe n'est pas
# écrit dans ce fichier.
#
#   sudo SMTP_HOST=smtp.arpt.gov.gn SMTP_PORT=587 SMTP_USER=... \
#     SMTP_PASS=... SMTP_FROM='CSIRT-ARPT <csirt@arpt.gov.gn>' \
#     deploy/scripts/configure-smtp.sh
set -eu

if [ "$(id -u)" -ne 0 ]; then
  echo "Lancer ce script avec sudo." >&2
  exit 1
fi

if [ -z "${SMTP_HOST:-}" ] || [ -z "${SMTP_FROM:-}" ] || [ -z "${SMTP_USER:-}" ] || [ -z "${SMTP_PASS:-}" ]; then
  echo "Définir SMTP_HOST, SMTP_FROM, SMTP_USER et SMTP_PASS." >&2
  exit 1
fi

SMTP_PORT="${SMTP_PORT:-587}"
case "$SMTP_PORT" in
  25|465|587) ;;
  *)
    echo "Port SMTP refusé : utiliser 25, 465 ou 587." >&2
    exit 1
    ;;
esac
SMTP_SECURE="${SMTP_SECURE:-false}"

if [ -z "${KUBECONFIG:-}" ] && [ -f /etc/rancher/k3s/k3s.yaml ]; then
  export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
fi

if command -v k3s >/dev/null 2>&1; then
  kctl() { k3s kubectl "$@"; }
else
  kctl() { kubectl "$@"; }
fi

allow_smtp() {
  ns="$1"
  cat <<EOF | kctl -n "$ns" apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: csirt-web-smtp
spec:
  podSelector:
    matchLabels:
      app: csirt-web
  policyTypes:
    - Egress
  egress:
    - to:
        - ipBlock:
            cidr: 0.0.0.0/0
      ports:
        - protocol: TCP
          port: 25
        - protocol: TCP
          port: 465
        - protocol: TCP
          port: 587
EOF
}

save_smtp() {
  ns="$1"
  echo "Messagerie dans ${ns}."
  kctl -n "$ns" delete job csirt-smtp --ignore-not-found >/dev/null
  kctl -n "$ns" delete secret csirt-smtp --ignore-not-found >/dev/null
  kctl -n "$ns" create secret generic csirt-smtp \
    --from-literal=SMTP_HOST="$SMTP_HOST" \
    --from-literal=SMTP_PORT="$SMTP_PORT" \
    --from-literal=SMTP_USER="$SMTP_USER" \
    --from-literal=SMTP_PASS="$SMTP_PASS" \
    --from-literal=SMTP_FROM="$SMTP_FROM" \
    --from-literal=SMTP_SECURE="$SMTP_SECURE"

  cat <<'EOF' | kctl -n "$ns" apply -f -
apiVersion: batch/v1
kind: Job
metadata:
  name: csirt-smtp
spec:
  backoffLimit: 1
  ttlSecondsAfterFinished: 600
  template:
    metadata:
      labels:
        app: csirt-migrate
    spec:
      restartPolicy: Never
      containers:
        - name: smtp
          image: docker.io/library/csirt-arpt:migrate
          imagePullPolicy: IfNotPresent
          envFrom:
            - secretRef:
                name: csirt-app
            - secretRef:
                name: csirt-smtp
          command: ["node", "-e"]
          args:
            - |
              const { PrismaClient } = require("@prisma/client");
              const prisma = new PrismaClient();
              (async function () {
                try {
                  const entries = {
                    smtpHost: process.env.SMTP_HOST || "",
                    smtpPort: process.env.SMTP_PORT || "587",
                    smtpSecure: process.env.SMTP_SECURE === "true" ? "true" : "false",
                    smtpUser: process.env.SMTP_USER || "",
                    smtpPassword: process.env.SMTP_PASS || "",
                    smtpFromEmail: process.env.SMTP_FROM || "",
                  };
                  if (!entries.smtpHost || !entries.smtpFromEmail || !entries.smtpUser || !entries.smtpPassword) {
                    throw new Error("Configuration SMTP incomplète.");
                  }
                  for (const key of Object.keys(entries)) {
                    const value = entries[key];
                    await prisma.platformSetting.upsert({
                      where: { key },
                      create: { key, value },
                      update: { value },
                    });
                  }
                  console.log("SMTP enregistré pour " + entries.smtpFromEmail + " via " + entries.smtpHost + ":" + entries.smtpPort);
                } catch (err) {
                  console.error(err && err.message ? err.message : err);
                  process.exitCode = 1;
                } finally {
                  await prisma.$disconnect();
                }
              })();
EOF

  if ! kctl -n "$ns" wait --for=condition=complete job/csirt-smtp --timeout=180s; then
    kctl -n "$ns" logs job/csirt-smtp || true
    kctl -n "$ns" delete secret csirt-smtp --ignore-not-found >/dev/null
    echo "Échec dans ${ns}." >&2
    exit 1
  fi
  kctl -n "$ns" logs job/csirt-smtp
  kctl -n "$ns" delete secret csirt-smtp --ignore-not-found >/dev/null
  kctl -n "$ns" rollout restart deploy/csirt-web
}

allow_smtp csirt-preprod
allow_smtp csirt-prod
save_smtp csirt-preprod
save_smtp csirt-prod
echo "Les confirmations d’abonnement et les invitations correspondant partent par ce serveur."
