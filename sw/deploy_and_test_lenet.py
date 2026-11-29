# deploy_and_test_lenet.py - upload LeNet deploy files to PYNQ-Z2 and run e2e selftest.
import os
import paramiko

HOST = '192.168.2.99'
USER = 'xilinx'
PWD = 'xilinx'
SRC = r'D:\fpga_projects\ai_nn_lenet\pynq_deploy'
DST = '/home/xilinx/lenet_deploy'
FILES = ['lenet_accel.bit', 'lenet_accel.hwh', 'lenet_axi.py',
         'run_lenet_selftest.py', 'board_golden.json']
LOG = r'D:\fpga_projects\pynq_image\board_lenet_selftest_log.txt'

cli = paramiko.SSHClient()
cli.set_missing_host_key_policy(paramiko.AutoAddPolicy())
cli.connect(HOST, username=USER, password=PWD, timeout=15)
print('SSH connected', flush=True)

sftp = cli.open_sftp()
try:
    sftp.stat(DST)
except IOError:
    sftp.mkdir(DST)
for name in FILES:
    local = os.path.join(SRC, name)
    remote = DST + '/' + name
    sftp.put(local, remote)
    print('uploaded %s (%d bytes)' % (name, os.path.getsize(local)), flush=True)
sftp.close()

cmd = ('cd %s && echo %s | sudo -S XILINX_XRT=/usr '
       '/usr/local/share/pynq-venv/bin/python3 run_lenet_selftest.py 2>&1'
       % (DST, PWD))
stdin, stdout, stderr = cli.exec_command(cmd, timeout=300)
out = stdout.read().decode('utf-8', 'replace')
err = stderr.read().decode('utf-8', 'replace')
cli.close()
text = out + ('\n[stderr]\n' + err if err.strip() else '')
print(text, flush=True)
with open(LOG, 'w', encoding='utf-8') as f:
    f.write(text)
print('LOG SAVED: ' + LOG, flush=True)
