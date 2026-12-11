#!/usr/bin/env python3
"""Extract the files from a FAT12 floppy disk image (.img), such as the
original 360 KB Leisure Suit Larry 1 disks. Python 3.8+, standard library only.

Usage (run from this folder):
  python3 extract_disk.py DISK.img            list the files
  python3 extract_disk.py DISK.img OUTDIR     extract them, keeping their dates

The image itself is never changed. Deleted files and long names are skipped.
"""
import sys, struct, os, datetime
def extract(img, out, listonly=False):
    d=open(img,'rb').read()
    bps,spc,res,nf,nroot,tot,media,spf=struct.unpack_from('<HBHBHHBH',d,11)
    print(img, 'OEM',d[3:11],'bps',bps,'spc',spc,'res',res,'fats',nf,'root',nroot,'tot',tot,'media',hex(media),'spf',spf)
    fat=d[res*bps:(res+spf)*bps]
    rootoff=(res+nf*spf)*bps; dataoff=rootoff+nroot*32
    def nxt(c):
        o=c*3//2; v=fat[o]|fat[o+1]<<8
        return v>>4 if c&1 else v&0xfff
    def chain(c):
        while 2<=c<0xff8:
            yield c; c=nxt(c)
    def readdir(entries, path):
        for i in range(0,len(entries),32):
            e=entries[i:i+32]
            if e[0]==0: break
            if e[0]==0xe5 or e[11]==0x0f: continue
            name=e[0:8].decode('cp437').rstrip(); ext=e[8:11].decode('cp437').rstrip()
            attr=e[11]; t,dt,cl,size=struct.unpack_from('<HHHI',e,22)
            fn=name+('.'+ext if ext else '')
            if name in ('.','..'): continue
            ts=datetime.datetime(1980+(dt>>9),(dt>>5)&15 or 1,dt&31 or 1,t>>11,(t>>5)&63,(t&31)*2)
            if attr&8: print('  VOLUME', fn); continue
            p=os.path.join(path,fn)
            if attr&0x10:
                data=b''.join(d[dataoff+(c-2)*spc*bps:dataoff+(c-1)*spc*bps] for c in chain(cl))
                print('  DIR ',p); 
                if not listonly: os.makedirs(os.path.join(out,p),exist_ok=True)
                readdir(data,p); continue
            data=b''.join(d[dataoff+(c-2)*spc*bps:dataoff+(c-1)*spc*bps] for c in chain(cl))[:size]
            print('  %-14s %7d %s attr=%02x'%(p,size,ts,attr), '' if len(data)==size else 'SHORT!')
            if not listonly:
                fp=os.path.join(out,p); open(fp,'wb').write(data)
                os.utime(fp,(ts.timestamp(),ts.timestamp()))
    readdir(d[rootoff:dataoff],'')
extract(sys.argv[1], sys.argv[2] if len(sys.argv)>2 else '', len(sys.argv)<3)
