"""Speaks an invented meeting into two aligned files, you.wav and them.wav, with macOS voices."""
import subprocess, sys, wave
out = sys.argv[1]
talk = [("them","Morning. So the bike repair kiosk opens on March ninth, not the second. The landlord needs one more week for the power."),
("you","Okay, March ninth. Does that change the electrician?"),
("them","No, he is booked for the third and he can finish in two days."),
("you","Good. I am still worried about price. Eighteen dollars for a tune up feels high for students."),
("them","We tested it. Out of forty riders, twenty six said they would pay fifteen. Only eleven would pay eighteen."),
("you","Then let us open at fifteen, and look at it again after the first month."),
("them","Agreed. Fifteen dollars, and we review it on April tenth."),
("you","Who is ordering the spare tubes?"),
("them","I will. I will order two hundred tubes by Friday. Can you write the sign for the window?"),
("you","Yes, I will send you the sign text tomorrow."),
("them","One open question. We have not decided if we take cash. Let us ask Omar, since he runs the till.")]
R=22050; tracks={"you":bytearray(),"them":bytearray()}
for who,text in talk:
    f=f"{out}/part.wav"; subprocess.run(["say","-v","Reed (English (US))" if who=="you" else "Flo (English (US))","-o",f,f"--data-format=LEI16@{R}",text],check=True)
    w=wave.open(f); d=w.readframes(w.getnframes())+b"\0\0"*int(R*.5)
    for k in tracks: tracks[k]+= d if k==who else b"\0"*len(d)
for k,v in tracks.items():
    w=wave.open(f"{out}/{k}.wav","w"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(R); w.writeframes(bytes(v)); w.close()
print(len(tracks["you"])/2/R,"seconds")
