locals {
  apt_retries = {
    path        = "/etc/apt/apt.conf.d/80-hw2-retries"
    permissions = "0644"
    content     = "Acquire::Retries \"8\";\n"
  }

  bootstrap = merge(
    {
      nginx = {
        package_update = true
        packages       = ["nginx"]
        write_files = [
          local.apt_retries,
          {
            path        = "/opt/hw2/nginx.conf"
            permissions = "0644"
            content     = templatefile("${path.module}/deploy/nginx.conf.tftpl", { backend_ips = local.initial_backend_ips })
          }
        ]
        runcmd = [
          ["bash", "-ec", "install -m 0644 /opt/hw2/nginx.conf /etc/nginx/conf.d/logbroker.conf && rm -f /etc/nginx/sites-enabled/default && nginx -t && systemctl enable --now nginx && systemctl reload nginx"],
        ]
      }
      database = {
        package_update = true
        packages       = ["docker.io"]
        write_files = [
          local.apt_retries,
          {
            path        = "/usr/local/sbin/hw2-start-clickhouse"
            permissions = "0755"
            content     = templatefile("${path.module}/deploy/clickhouse.sh.tftpl", { database_ip = local.database_ip })
          }
        ]
        runcmd = [
          ["bash", "/usr/local/sbin/hw2-start-clickhouse"],
        ]
      }
    },
    {
      for name, address in local.backend_ips : name => {
        write_files = [
          {
            path        = "/opt/logbroker/logbroker.py"
            permissions = "0644"
            encoding    = "b64"
            content     = filebase64("${path.module}/logbroker.py")
          },
          {
            path        = "/etc/systemd/system/logbroker.service"
            permissions = "0644"
            content = templatefile("${path.module}/deploy/logbroker.service.tftpl", {
              backend_name = name
              backend_ip   = address
              database_ip  = local.database_ip
            })
          }
        ]
        runcmd = [
          ["systemctl", "daemon-reload"],
          ["systemctl", "enable", "--now", "logbroker"],
        ]
      }
    }
  )
}
