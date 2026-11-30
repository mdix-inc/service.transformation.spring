# Debugging the MDMI Transformation Service on Windows

This guide helps you collect information about why the transformation
service appears to "hang" on your computer, and (in many cases) fix it
yourself. Follow the steps **in order**. Every command can be copied
and pasted — you do not need to type anything by hand.

> **If anything looks different from what is described, or a command
> prints an error you don't understand — don't worry. Just copy the
> error text into an email/Teams message and send it back. There are no
> wrong answers; every error message is useful information.**

---

## Step 1 — Open PowerShell

1. Press the **Windows key** on your keyboard.
2. Type: `powershell`
3. Click **Windows PowerShell** (or "Terminal" / "PowerShell") in the results.

You should now see a window with a prompt like:

```
PS C:\Users\YourName>
```

Every command below is run in this window. To run a command:
**copy it, right-click inside the PowerShell window to paste it, then press Enter.**

---

## Step 2 — Make sure Docker Desktop is running

1. Look in the system tray (bottom-right corner of the screen, near the
   clock — you may need to click the small **^** arrow to see hidden icons).
2. Find the **Docker whale icon**.
   - If it is **not there**: Docker Desktop is not running. Launch it from
     the Start menu (type "Docker Desktop", click it), wait 1–2 minutes
     until the whale icon stops animating, then continue.
   - If the whale is **animated/flickering**, Docker is still starting —
     wait until it is steady.

Now verify Docker responds. Run this command:

```powershell
docker --version
```

**Expected result:** a line like `Docker version 27.x.x, build ...`

If instead you see an error like `error during connect` or `cannot find
the file`, Docker Desktop is still starting or has a problem — wait a
minute and try again, or reboot the computer and start Docker Desktop
first.

---

## Step 3 — Get the latest version of the service image

The bug may already be fixed in the newest image. Pull it:

```powershell
docker pull mdmiservices/transformation:latest
```

**Expected result:** several lines ending with something like
`Status: Downloaded newer image ...` or `Image is up to date ...`.

---

## Step 4 — Restart the service

The service is usually started from a `docker-compose-local.yml` file in
a project folder. Navigate to that folder first — it is typically
inside the project you cloned (e.g. `com.mdmi.smile-x12-fhir`).
Adjust the path if your copy lives somewhere else:

```powershell
cd $HOME\git\com.mdmi.smile-x12-fhir
docker compose -f docker-compose-local.yml up -d --force-recreate mdmi-gettingstarted
```

**Expected result:** lines like `Container mdmi-gettingstarted Started`.

> If the `cd` command fails, the project is in a different folder on
> your machine. Ask whoever set it up where it lives, and use that path
> instead of `$HOME\git\com.mdmi.smile-x12-fhir`.

Give the service ~60 seconds to start, then check it is running:

```powershell
docker ps
```

**Expected result:** a table that includes `mdmi-gettingstarted` with
status `Up X minutes`.

---

## Step 5 — Reproduce the problem (and time it)

Send a test transformation request. Paste this whole block at once:

```powershell
Measure-Command {
    Invoke-RestMethod -Uri "http://localhost:8282/mdmi/transformation/byvalue?source=X12.278RequestX217&target=FHIRR4JSON.R401" `
        -Method Post -ContentType "text/plain" `
        -InFile ".\template\uc3\UC3\UC3.edi"
}
```

(If the `.edi` file path is wrong, any small text file works for the
test — what matters is whether the request *returns* or *hangs*.)

**Watch what happens — this is the key observation:**

- **If it returns in a few seconds (even with an error):** good — the
  service is *not* hanging right now. Skip to Step 7 and collect the
  diagnostics anyway.
- **If it sits there for more than ~2 minutes with no output:** the
  hang is reproduced. **Leave this PowerShell window alone** (do not
  press Ctrl+C yet) and **open a second PowerShell window** (repeat
  Step 1) to run the diagnostics in Step 6 while it is still hanging.

---

## Step 6 — Collect diagnostics WHILE it hangs

Run these in your **second** PowerShell window, while the request from
Step 5 is still stuck (or right after reproducing the problem).
Each one is a single copy-paste line:

**a) Is the service working hard or idle?**

```powershell
docker stats mdmi-gettingstarted --no-stream
```

Look at the `CPU %` column:
- **High (e.g. 90–400%)** → the service is working but starved for
  resources → go to **Step 8 (the fix)**.
- **Near 0%** → it is truly stuck → send us the outputs from this step.

**b) Snapshot of what the service is doing (thread dump):**

```powershell
docker exec mdmi-gettingstarted jcmd 1 Thread.print > $HOME\mdmi-threaddump.txt
```

**c) Memory usage:**

```powershell
docker exec mdmi-gettingstarted jcmd 1 GC.heap_info > $HOME\mdmi-memory.txt
```

**d) The service's own log:**

```powershell
docker logs mdmi-gettingstarted --tail 500 > $HOME\mdmi-log.txt 2>&1
```

**e) Which image version you have:**

```powershell
docker images --digests mdmiservices/transformation > $HOME\mdmi-image.txt
```

---

## Step 7 — Send the results back

You now have (up to) 4 new files in your home folder
(`C:\Users\<you>`):

- `mdmi-threaddump.txt`
- `mdmi-memory.txt`
- `mdmi-log.txt`
- `mdmi-image.txt`

Attach all of them to an email/Teams message and send them to the team.
Also tell us:

1. What `docker stats` showed for CPU % (Step 6a).
2. Whether the request in Step 5 eventually returned or you gave up —
   and roughly how long you waited.
3. How much RAM your computer has: press **Ctrl+Shift+Esc** →
   **Performance** tab → **Memory** → the number in the top-right
   (e.g. "16.0 GB").

To find the files quickly, run:

```powershell
explorer $HOME
```

and look for the `mdmi-*.txt` files.

---

## Step 8 — The likely fix (resource starvation)

The most common cause of this hang on Windows is that Docker Desktop's
virtual machine does not have enough memory/CPU. The service asks for
up to ~6 GB of heap; if Docker's VM only has 2–4 GB total, it chokes
during startup work.

**How to give Docker more resources:**

### Option A — Docker Desktop settings (easiest)

1. Click the **Docker whale icon** in the system tray → **Settings**
   (gear icon).
2. Go to **Resources**.
3. Set:
   - **Memory:** at least **8 GB** (if your computer has 16 GB or more).
   - **CPUs:** at least **4**.
4. Click **Apply & restart**.
5. Wait for the whale to stop animating, then repeat Step 4 and Step 5.

### Option B — .wslconfig file (if Option A is greyed out or WSL2)

1. In PowerShell, open the file in Notepad (it creates it if missing):

   ```powershell
   notepad $HOME\.wslconfig
   ```

2. If asked "Do you want to create a new file?", click **Yes**.
3. Paste exactly this into the file:

   ```ini
   [wsl2]
   memory=10GB
   processors=4
   ```

   (If your PC only has 8 GB of RAM total, use `memory=6GB` instead.)

4. **Save** the file (Ctrl+S) and close Notepad.
5. Restart the WSL/Docker VM:

   ```powershell
   wsl --shutdown
   ```

6. Restart **Docker Desktop** from the Start menu, wait for the whale
   to be steady, then repeat Step 4 and Step 5.

---

## Quick reference — all commands in one block

If you'd rather run everything at once, paste this entire block into
PowerShell **while the request is hanging**. It collects all
diagnostics into `$HOME\mdmi-debug\`:

```powershell
New-Item -ItemType Directory -Force $HOME\mdmi-debug | Out-Null
docker --version > $HOME\mdmi-debug\docker-version.txt 2>&1
docker ps > $HOME\mdmi-debug\docker-ps.txt 2>&1
docker stats mdmi-gettingstarted --no-stream > $HOME\mdmi-debug\stats.txt 2>&1
docker exec mdmi-gettingstarted jcmd 1 Thread.print > $HOME\mdmi-debug\threaddump.txt 2>&1
docker exec mdmi-gettingstarted jcmd 1 GC.heap_info > $HOME\mdmi-debug\memory.txt 2>&1
docker logs mdmi-gettingstarted --tail 500 > $HOME\mdmi-debug\log.txt 2>&1
docker images --digests mdmiservices/transformation > $HOME\mdmi-debug\image.txt 2>&1
Compress-Archive -Path $HOME\mdmi-debug\* -DestinationPath $HOME\mdmi-debug.zip -Force
Write-Host "Done. Send the file $HOME\mdmi-debug.zip to the team."
```

When it finishes it prints `Done.` — send us the file
`mdmi-debug.zip` in your home folder (`C:\Users\<you>`).

---

## What each piece means (for whoever reads the results)

| Observation | Meaning |
|---|---|
| `docker stats` CPU ~0%, thread dump parked in `org.apache.daffodil` / `scala.` code | Real stall inside schema compile — needs developer investigation |
| `docker stats` CPU pegged, `GC.heap_info` near max | Resource starvation → Step 8 fix |
| `mdmi-log.txt` ends at "Compiling and caching DFDL schema" | Confirmed: the hang is the DFDL compile |
| `mdmi-image.txt` digest ≠ `sha256:0c0e2a55…` | Stale image → re-run Step 3 |
| Log shows `Network is unreachable` for `host.docker.internal:8080` | FHIR terminology server not running on the host — noisy but not the hang |
