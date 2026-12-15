# TD-based Infrastructure Proposal for Agent-Environment Decoupling in Web of Things Environments

Este projeto implementa uma infraestrutura de integração entre agentes autônomos e dispositivos IoT utilizando Thing Descriptions (TDs) da Web of Things (WoT). O agente descobre as interfaces dos recursos em tempo de execução e as utiliza para perceber e atuar no ambiente de acordo com seus objetivos, sem conhecer previamente os identificadores, as affordances e os tópicos MQTT dos dispositivos.

A implementação utiliza JaCaMo, Node-RED, Mosquitto e ESP32, visando favorecer o paradigma *arrive-and-operate* em ambientes compatíveis. O projeto encontra-se em desenvolvimento.

## Arquitetura

```mermaid
flowchart LR
    A["BDI Agent<br/>Jason"] <-->|"Perceptions and actions"| I["WoT Interface<br/>CArtAgO / WoTArt"]
    I <-->|"HTTP / REST"| G["WoT Gateway<br/>Node-RED"]
    T["Thing Descriptions"] -->|"TD catalog"| G
    G <-->|"MQTT"| B["MQTT Broker<br/>Mosquitto"]
    B <-->|"MQTT"| D["IoT Device<br/>ESP32"]
```

| Componente | Tecnologia | Responsabilidade |
| --- | --- | --- |
| BDI Agent | JaCaMo / Jason | Interpretar as informações descobertas, avaliar objetivos, selecionar ações e verificar o estado reportado. |
| WoT Interface | CArtAgO / `WoTArt.java` | Obter e interpretar TDs, disponibilizar percepções e solicitar interações ao gateway. |
| WoT Gateway | Node-RED | Gerenciar o catálogo de TDs, resolver as Forms, validar dados e encaminhar interações entre HTTP e MQTT. |
| MQTT Broker | Mosquitto | Gerenciar a troca de mensagens MQTT entre o gateway, o dispositivo e a aplicação de envio de objetivos. |
| IoT Device | ESP32 | Publicar propriedades e eventos e executar ações sobre o LED. |
| Thing Descriptions | WoT TD 1.1 | Descrever as interfaces dos dispositivos, seus tipos semânticos, esquemas de dados e Forms. |

## Funcionamento

1. O agente Bob é associado ao artefato `wot_interface` por meio do namespace `wot`.
2. Na inicialização, o agente solicita o catálogo de TDs, interpreta as descrições e incorpora os fatos descobertos à sua base de crenças.
3. O gateway estabelece as subscrições MQTT a partir das Forms das TDs e encaminha as propriedades e os eventos ao artefato.
4. Ao receber um objetivo, o agente avalia o estado observado e seleciona uma ação compatível, caso necessário.
5. O gateway resolve a interação pela TD, publica o comando MQTT e o agente verifica o resultado por meio do estado reportado pelo dispositivo.

### Dispositivo IoT

O ESP32 é descrito pelo arquivo [`device_01.td.json`](wot/things/device_01.td.json).

| Categoria | Interface | Descrição |
| --- | --- | --- |
| Property | `illuminance` | Iluminância sintética de 0 a 1000 lx. |
| Property | `ledState` | Estado lógico do LED: `on` ou `off`. |
| Action | `setLed` | Liga ou desliga o LED. |
| Event | `lowIlluminance` | Entrada na faixa abaixo de 100 lx. |
| Event | `highIlluminance` | Entrada na faixa acima de 800 lx. |

O LED é acionado fisicamente pelo GPIO 2 do ESP32. A iluminância é gerada por software e publicada a cada 10 segundos; não é medida por um sensor físico. Os tipos semânticos utilizados estão descritos em [DOMAIN_VOCABULARY.md](DOMAIN_VOCABULARY.md).

## Estrutura do projeto

```text
project_wot_decoupling/
├── app_jacamo/
│   ├── main.jcm
│   ├── bob.asl
│   ├── logging.properties
│   └── src/env/net/WoTArt.java
├── node-red/
│   ├── flows/flows.json
│   ├── settings.js
│   ├── tdRegistry.js
│   ├── tdObservationBindings.js
│   └── package.json
├── mosquitto/config/mosquitto.conf
├── wot/things/device_01.td.json
├── sketchESP/
│   ├── sketchESP.ino
│   └── secrets.example.h
├── AppMsgBob.py
├── docker-compose.yml
├── requirements.txt
├── DOMAIN_VOCABULARY.md
├── THIRD_PARTY_NOTICES.md
├── licenses/Apache-2.0.txt
├── .gitignore
└── README.md
```

## Instalação e configuração

### Pré-requisitos

- Docker e Docker Compose.
- ESP32 com LED no GPIO 2 (ajuste o pino conforme a placa).
- Arduino IDE com suporte ao ESP32 e bibliotecas ArduinoJson 7 e PubSubClient.
- Python 3 (opcional, para executar o cliente de envio de objetivos).

O Docker Compose utiliza as imagens JaCaMo 1.1, Node-RED 4.1.0 e Eclipse Mosquitto 2.

### 1. Configurar o broker MQTT

Na raiz do projeto, crie os diretórios locais e configure um usuário MQTT:

```bash
mkdir -p mosquitto/config mosquitto/data mosquitto/log

docker compose run --rm --no-deps -it --user 0:0 --entrypoint sh mosquitto -c '
  set -e
  file=/mosquitto/config/passwd
  if [ -e "$file" ]; then
    echo "Arquivo de senhas já existe; não será sobrescrito." >&2
    exit 1
  fi
  mosquitto_passwd -c "$file" wot_user
  chown mosquitto:mosquitto "$file"
  chmod 600 "$file"
'
```

Informe uma senha própria. Se necessário, ajuste as permissões dos diretórios montados aos usuários dos contêineres.

### 2. Inicializar JaCaMo, Node-RED e Mosquitto

```bash
docker compose config --quiet
docker compose up -d
```

Acesse o Node-RED em <http://localhost:1880>. No fluxo **WoT Gateway**, edite a configuração do broker compartilhado pelos nós MQTT:

| Parâmetro | Valor |
| --- | --- |
| Host | `mosquitto` |
| Porta | `1883` |
| Usuário | `wot_user` |
| Senha | Definida na etapa anterior |

Faça o Deploy e aguarde a conexão dos nós MQTT. Reinicie o MAS para que o agente solicite novamente o catálogo e as subscrições:

```bash
docker compose restart mas
docker compose logs -f mas nodered
```

### 3. Configurar o ESP32

Crie o arquivo local de credenciais:

```bash
cp sketchESP/secrets.example.h sketchESP/secrets.h
```

Preencha `secrets.h` com os dados da rede Wi-Fi, o endereço IP do host Docker acessível pelo ESP32 e as credenciais MQTT criadas anteriormente (`wot_user` e sua senha).

Abra `sketchESP/sketchESP.ino` na Arduino IDE, compile e envie o firmware para o dispositivo. O ESP32 utiliza a porta MQTT 1883 do host Docker, não o hostname interno `mosquitto`.

## Utilização

Aguarde a mensagem `Discovery status: ready` e a primeira observação do estado do LED nos logs do agente antes de enviar objetivos.

O arquivo `AppMsgBob.py` disponibiliza um cliente MQTT para envio de objetivos de alto nível ao agente.

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
MQTT_USER=wot_user python AppMsgBob.py
```

Informe a senha MQTT quando solicitada. Opcionalmente, configure `MQTT_HOST`, `MQTT_PORT`, `MQTT_USER` e `MQTT_PASSWORD` por variáveis de ambiente. O host padrão é `localhost` e a porta é `1883`.

| Objetivo | Descrição |
| --- | --- |
| `light_on` | Solicitar que o LED esteja ligado. |
| `light_off` | Solicitar que o LED esteja desligado. |

Os objetivos também podem ser publicados por outro cliente MQTT autenticado no tópico `wot/agents/bob`, sem retenção, com payload JSON:

```json
{"goal": "light_on"}
```

O agente não realiza uma ação redundante quando o último estado observado já satisfaz o objetivo. A publicação de um objetivo ou a aceitação de uma ação pelo gateway não garante sua execução física; acompanhe o resultado e as observações nos logs do MAS.

Para encerrar a infraestrutura:

```bash
docker compose down
```

## Configuração do ambiente

O workspace padrão é `room_01`. Em [`app_jacamo/main.jcm`](app_jacamo/main.jcm), o agente é associado ao artefato pelo namespace genérico `wot`:

```jcm
agent bob {
    focus: wot::room_01.wot_interface
}

workspace room_01 {
    artifact wot_interface: net.WoTArt(
        "http://nodered:1880/act",
        "http://nodered:1880/things"
    )
}
```

Para implantar o agente em outro ambiente, por exemplo `laboratory_04`:

1. Altere o nome do workspace na declaração e no `focus` de `main.jcm`.
2. Configure `WOT_WORKSPACE=laboratory_04` no serviço `nodered` de `docker-compose.yml`.
3. Disponibilize em `wot/things/` as TDs correspondentes aos recursos desse ambiente e configure os dispositivos de acordo com suas descrições.
4. Recrie os serviços:

```bash
docker compose up -d --force-recreate mas nodered
```

Mantenha o namespace `wot`, o artefato `wot_interface` e o código `bob.asl` inalterados. O nome do workspace não seleciona automaticamente um catálogo ou broker diferente.

## Observações

- A implementação utiliza um catálogo local de TDs carregado na inicialização, um broker MQTT e um vocabulário de domínio compartilhado. Ao alterar o catálogo, reinicie o Node-RED e depois o MAS.
- As TDs utilizam um perfil MQTT/JSON com vocabulários locais e um subconjunto das interações e esquemas de dados WoT. A implementação não oferece conformidade integral com todas as especificações WoT.
- Os estados retidos podem estar desatualizados. A implementação não garante atualidade das observações nem correlação causal entre comandos e estados reportados.
- Trata-se de uma infraestrutura de laboratório. O MQTT utiliza autenticação sem TLS; não exponha os serviços diretamente à internet.
- Não publique credenciais locais, `secrets.h`, arquivos de senha ou configurações de execução. Consulte o `.gitignore` e os avisos de componentes de terceiros em [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
