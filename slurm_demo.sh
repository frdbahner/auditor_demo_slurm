sudo dnf install -y https://download.postgresql.org/pub/repos/yum/reporpms/EL-9-x86_64/pgdg-redhat-repo-latest.noarch.rpm
sudo dnf -qy module disable postgresql
sudo dnf install -y postgresql17-server
sudo /usr/pgsql-17/bin/postgresql-17-setup initdb
sudo systemctl enable postgresql-17
sudo systemctl start postgresql-17
sudo -u postgres psql -c "ALTER USER postgres WITH PASSWORD 'password';"
export PGPASSWORD="password"
psql -h localhost -U postgres -c "CREATE DATABASE auditor;"

curl https://linuxsoft.cern.ch/wlcg/RPM-GPG-KEY-wlcg > /etc/pki/rpm-gpg/RPM-GPG-KEY-wlcg
yum-config-manager --add-repo https://linuxsoft.cern.ch/wlcg/wlcg-el9.repo
yum-config-manager --enable wlcg
### Install specific version for AUDITOR components
export AUDITOR_VERSION=0.11.2-1
dnf -y install auditor-${AUDITOR_VERSION} auditor_apel_plugin-${AUDITOR_VERSION} auditor-slurm-collector-${AUDITOR_VERSION}

psql -h localhost -U postgres -d auditor -f /usr/share/auditor/migrations/20220322080444_create_accounting_table.sql
psql -h localhost -U postgres -d auditor -f /usr/share/auditor/migrations/20240503141800_convert_meta_component_to_jsonb.sql

sudo cp auditor.yml /etc/auditor/auditor.yml
systemctl enable auditor.service
systemctl start auditor.service
systemctl status auditor.service

sudo cp auditor_apel_plugin.yml /etc/auditor/auditor_apel_plugin.yml

pushd /opt/auditor_apel_plugin/
openssl genrsa -out cert.key 2048
openssl req -new -key cert.key -out cert.csr -batch
openssl x509 -req -days 3650 -in cert.csr -signkey cert.key -out cert.crt
popd

systemctl enable auditor_apel_plugin
systemctl start auditor_apel_plugin
systemctl status auditor_apel_plugin.service

sudo dnf update -y
sudo dnf install epel-release -y
sudo useradd -r -s /sbin/nologin slurm
sudo dnf install slurm slurm-slurmctld slurm-slurmd slurm-slurmdbd -y

sudo mkdir -p /var/spool/slurmctld /var/spool/slurmd
sudo mkdir -p /var/run/slurm /var/log/slurm
sudo mkdir -p /etc/slurm

sudo chown slurm:slurm /var/spool/slurmctld
sudo chown root:root   /var/spool/slurmd
sudo chown slurm:slurm /var/run/slurm /var/log/slurm
sudo chmod 755 /var/run/slurm /var/log/slurm

sudo cp slurm.conf /etc/slurm/slurm.conf
HOSTNAME=`hostname -s`
IFS='.' read -r id  DOMAINNAME <<< `hostname -f`
sudo sed -i 's/localhost/${HOSTNAME}/g' /etc/slurm/slurm.conf
sudo sed -i 's/localdomain/${DOMAINNAME}/g' /etc/slurm/slurm.conf


sudo dnf install munge munge-libs -y
sudo sh -c 'dd if=/dev/urandom bs=1 count=1024 > /etc/munge/munge.key'
sudo chmod 400 /etc/munge/munge.key
sudo chown munge:munge /etc/munge/munge.key

systemctl enable munge
systemctl restart munge
systemctl status munge

sudo dnf install -y mariadb-server
sudo systemctl enable --now mariadb

sudo mysql -e "CREATE DATABASE slurm_acct_db;"
sudo mysql -e "CREATE USER 'slurm'@'localhost' IDENTIFIED BY 'slurm';"
sudo mysql -e "GRANT ALL PRIVILEGES ON slurm_acct_db.* TO 'slurm'@'localhost';"
sudo mysql -e "FLUSH PRIVILEGES;"

sudo cp slurmdb.conf /etc/slurm/slurmdbd.conf

sudo chown slurm:slurm /etc/slurm/slurmdbd.conf
sudo chmod 600 /etc/slurm/slurmdbd.conf

sudo systemctl enable --now slurmdbd
sudo systemctl status slurmdbd

sudo systemctl enable --now slurmctld
sudo systemctl status slurmctld

sudo systemctl enable --now slurmd
sudo systemctl status slurmd

sudo sacctmgr add cluster linux
sudo systemctl restart slurmctld

sinfo
scontrol ping

sudo cp auditor_slurm_collector.yml /etc/auditor/auditor-slurm-collector.yml

sudo cp auditor-slurm-collector.service /usr/lib/systemd/system/auditor-slurm-collector.service

systemctl daemon-reload
systemctl enable auditor-slurm-collector.service
systemctl start auditor-slurm-collector.service

git clone https://github.com/frdbahner/auditor-demo.git
cd auditor-demo/slurm-demo
./insert_mock_jobs.sh
/opt/auditor_apel_plugin/venv/bin/python /opt/auditor_apel_plugin/venv/bin/auditor-apel-republish --config /etc/auditor/auditor_apel_plugin.yml -y 2026 -m 07 -s SITE_A  --dry-run
