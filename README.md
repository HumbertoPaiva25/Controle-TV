# Controle TV

App de iPhone que transforma o celular em controle remoto da TV LG (webOS).
Inspirado nas funções do "Stick: Controle Remoto Para TV", com visual e código próprios.

Testado no código para a LG 43UR7800PSA (webOS 25). Funciona com TVs LG webOS em geral.

## Funções

- Busca automática da TV no Wi-Fi, ou conexão pelo IP.
- Pareamento na primeira vez (você aceita o aviso na tela da TV). Depois conecta sozinho.
- Direcional com OK, voltar, início, configurações, sair e informações.
- Touchpad: deslizar para navegar, ou modo ponteiro (cursor do Magic Remote).
- Volume, mudo e canais. Segure o botão para repetir.
- Play, pausa, voltar e avançar.
- Teclado do iPhone: o texto aparece na hora na busca da TV.
- Teclado numérico e botões coloridos.
- Lista de apps da TV com ícones (Netflix, YouTube, Globoplay etc.).
- Troca de entrada (HDMI, TV ao vivo).
- Desligar a TV e apagar só a tela.

## Instalar no iPhone com um Mac (grátis)

1. Instale o Xcode 16 ou mais novo pela App Store do Mac.
2. Abra `ControleTV.xcodeproj`.
3. Clique no projeto > alvo **ControleTV** > aba **Signing & Capabilities**.
4. Em **Team**, escolha sua Apple ID (adicione em Xcode > Settings > Accounts, se precisar).
5. Se aparecer erro de Bundle Identifier, troque `com.humbertopaiva.controletv` por outro nome único.
6. Ligue o iPhone no Mac pelo cabo e escolha o iPhone no topo do Xcode.
7. No iPhone, ative Ajustes > Privacidade e Segurança > **Modo de Desenvolvedor** (pede para reiniciar).
8. No Xcode, clique em ▶︎ (Run).
9. No iPhone, autorize o desenvolvedor em Ajustes > Geral > VPN e Gerenciamento de Dispositivos.

Com Apple ID gratuita, o app vale 7 dias. Depois, repita o passo 8 para renovar.

## Instalar sem Mac

1. Suba esta pasta para um repositório no GitHub. A ação `.github/workflows/build.yml` compila o app num Mac da nuvem e gera `ControleTV-unsigned.ipa`.
2. Opção A, grátis: instale o arquivo `.ipa` com o **Sideloadly** num PC com Windows, usando sua Apple ID. Vale 7 dias.
3. Opção B, paga: com a conta Apple Developer (US$ 99/ano), publique no TestFlight e instale pelo app TestFlight. Vale 90 dias por versão.

## Primeiro uso

1. Deixe o iPhone e a TV no mesmo Wi-Fi.
2. Abra o app e toque em **Permitir** quando ele pedir acesso à rede local.
3. Escolha a TV na lista. Se ela não aparecer, digite o IP da TV
   (na TV: Configurações > Geral > Rede > Wi-Fi > Configurações avançadas).
4. Aceite o pedido que aparece na tela da TV.

Se a TV não aceitar a conexão, confira na TV: Configurações > Geral > Dispositivos >
**Ligar via Wi-Fi** / **LG Connect Apps** ativado.

## Limites conhecidos

- Ligar a TV pelo app não está incluído. O iOS exige uma permissão especial da Apple
  para enviar o sinal de "acordar" (Wake-on-LAN). Desligar funciona.
- O app ainda não foi compilado num Mac. Se o Xcode mostrar algum erro, me mande o texto.

## Estrutura

- `ControleTV/TV/LGTVClient.swift`: conexão com a TV (WebSocket seguro na porta 3001, pareamento, comandos).
- `ControleTV/TV/TVScanner.swift`: busca de TVs na rede.
- `ControleTV/Views/`: telas (controle, touchpad, teclado, números, apps, entradas, lista de TVs).
