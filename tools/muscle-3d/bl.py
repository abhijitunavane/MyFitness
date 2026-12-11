import socket, json, sys
def send(cmd, params=None, timeout=600):
    s=socket.create_connection(("127.0.0.1",9876),timeout=timeout)
    s.sendall(json.dumps({"type":cmd,"params":params or {}}).encode())
    buf=b""
    while True:
        c=s.recv(65536)
        if not c: break
        buf+=c
        try: return json.loads(buf)
        except ValueError: pass
    return json.loads(buf)
if __name__=="__main__":
    if sys.argv[1]=="code":
        print(json.dumps(send("execute_code",{"code":open(sys.argv[2]).read()}),indent=1)[:4000])
    else:
        print(json.dumps(send(sys.argv[1]),indent=1)[:4000])
