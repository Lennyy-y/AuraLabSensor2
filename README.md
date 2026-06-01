# AuraLab Sensor

> Point your iPhone at a Raspberry Pi, ask a question out loud — the AI answers and highlights the component live on the AR view.

[![Demo](https://img.youtube.com/vi/l2s9IU7tOwQ/maxresdefault.jpg)](https://www.youtube.com/watch?v=l2s9IU7tOwQ)

---

## Architecture

```mermaid
flowchart LR
    subgraph iOS ["📱 iOS App"]
        A(ARKit\nBoard Detection)
        B(Fingertip\nTracking)
        C(On-device STT)
    end

    subgraph Backend ["🖥️ Python Backend"]
        E(FastAPI)
        F(ChromaDB\nRAG)
        G(OpenAI LLM)
        H(Web Search)
    end

    C -->|POST /query| E --> F --> G
    G <-->|tool call| H
    G -->|answer + highlights| iOS
    iOS -->|TTS + AR glow| A
```

---

## Tech Stack

![Swift](https://img.shields.io/badge/Swift-FA7343?style=flat-square&logo=swift&logoColor=white)
![ARKit](https://img.shields.io/badge/ARKit-000000?style=flat-square&logo=apple&logoColor=white)
![Python](https://img.shields.io/badge/Python-3776AB?style=flat-square&logo=python&logoColor=white)
![FastAPI](https://img.shields.io/badge/FastAPI-009688?style=flat-square&logo=fastapi&logoColor=white)
![OpenAI](https://img.shields.io/badge/OpenAI-412991?style=flat-square&logo=openai&logoColor=white)
![LangChain](https://img.shields.io/badge/LangChain-1C3C3C?style=flat-square&logo=langchain&logoColor=white)
![ChromaDB](https://img.shields.io/badge/ChromaDB-FF6B35?style=flat-square&logoColor=white)

---

## Component Catalog

Supported Raspberry Pi 4 components:

`SoC` `WirelessChip` `EthernetController` `Ethernet` `USB_1` `USB_2` `HDMI` `3.5AV` `MicroUSB` `SDCard` `DSI_DP` `CSI` `PoE_Header` `GPIO`

---

## Quick Start

### Backend

```bash
cd auralabsensor-server/python_backend
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
```

Create `.env`:
```env
OPENAI_API_KEY=sk-...
```

```bash
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

> Mac and iOS device must be on the **same network** — `ipconfig getifaddr en0`

### iOS App

1. Open `AuraLabSensor.xcodeproj` in Xcode
2. Deploy to a physical device (ARKit requires hardware)
3. Settings → set **Assistant Endpoint** to `http://<MAC_IP>:8000/query`
4. Point at a Raspberry Pi 4 — cyan corners confirm detection
5. Speak a question → transcribed on-device, answered by backend, glows the part

---

## Project Structure

```
AuraLabSensor/                  iOS app (Swift / ARKit)
auralabsensor-server/
└── python_backend/
    ├── app/
    │   ├── api/                Endpoints & schemas
    │   ├── chains/             LangChain pipeline & prompts
    │   ├── services/           Retrieval, ranking, web search
    │   └── vectorstore/        ChromaDB ingestion
    ├── docs/manuals/           Raspberry Pi datasheets (PDF)
    └── requirements.txt
```

---

## Contributors

<table>
  <tr>
    <td align="center">
      <a href="https://github.com/Lennyy-y">
        <img src="https://github.com/Lennyy-y.png?size=100" width="80"/><br/>
        <sub><b>Lennyy-y</b></sub>
      </a>
    </td>
    <td align="center">
      <a href="https://github.com/GiladShekalim">
        <img src="https://github.com/GiladShekalim.png?size=100" width="80"/><br/>
        <sub><b>Gilad Shekalim</b></sub>
      </a>
    </td>
    <td align="center">
      <a href="https://github.com/AmitBarKama">
        <img src="https://github.com/AmitBarKama.png?size=100" width="80"/><br/>
        <sub><b>AmitBarKama</b></sub>
      </a>
    </td>
  </tr>
</table>
