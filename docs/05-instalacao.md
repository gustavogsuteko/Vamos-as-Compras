# Como instalar o app nos celulares

Regras da Apple e do Google conferidas em 26/12/2026. O que não deu para confirmar está marcado com **(não confirmado)**.

| Celular | Caminho recomendado | Custo |
|---|---|---|
| Poco F8 Ultra (Android) | Instalar o arquivo APK | Grátis |
| iPhone 16 | TestFlight | US$ 99 por ano |
| iPhone 16, só para experimentar | Versão web na tela inicial ou instalação pelo Mac | Grátis, com limitações |

Para os dois celulares verem a mesma despensa, o app precisa ter sido gerado **com o Firebase configurado**. Sem isso ele funciona em modo local: cada celular tem seus próprios dados, e o app avisa isso na tela.

## Android (Poco F8 Ultra)

### 1. Pegar o arquivo
1. No GitHub, abra o projeto e toque em **Actions**.
2. Abra a execução mais recente de **CI** com sinal verde, na branch `main`.
3. No fim da página, em **Artifacts**, baixe `vamos-as-compras-apk`. É preciso estar logado no GitHub.
4. O download é um `.zip`. Abra-o no gerenciador de arquivos e extraia o `app-arm64-v8a-release.apk`.

### 2. Instalar
1. Toque no `app-arm64-v8a-release.apk`.
2. O celular vai dizer que esse aplicativo não pode instalar apps. Toque em **Configurações** e autorize só o app que você usou para abrir o arquivo.
3. Volte e toque em **Instalar**. Pode aparecer um aviso de risco, porque o app não veio de uma loja. Só continue se o arquivo veio do seu próprio projeto.
4. Depois, desligue a autorização do passo 2.

Se a tela do passo 2 não aparecer, procure por **Instalar apps desconhecidos** na busca das Configurações. Na Xiaomi costuma ficar em *Segurança e privacidade > Mais segurança e privacidade > Permissões especiais*. O nome exato no HyperOS do F8 Ultra é **(não confirmado)**.

### Se o Android disser que o desenvolvedor não é verificado
Desde 30/09/2026 o Brasil está na primeira fase da verificação de desenvolvedores do Google. Nessa fase, o Google lista instalações feitas por lojas (Play, GetApps da Xiaomi, Galaxy Store e outras). Se ela já atinge um APK aberto direto do arquivo é **(não confirmado)**. A ampliação para todos os apps está prevista para 2027.

Se o bloqueio aparecer, há três saídas:
- **Fluxo avançado do Android:** liberado nas opções do desenvolvedor. Tem uma espera única de um dia e pode valer por 7 dias ou por tempo indeterminado.
- **Conta de distribuição limitada do Google:** para uso pessoal, sem verificação de identidade, até 50 aparelhos.
- **Instalação por cabo, com um computador (ADB).**

### Atualizar sem perder dados
- Instale o APK novo **por cima** do antigo. Não desinstale antes.
- Isso só funciona se os dois foram assinados com a **mesma chave**. Sem uma chave configurada, cada APK do GitHub sai com uma chave temporária diferente e o Android recusa a atualização.
- Desinstalar apaga o que está só no aparelho: tudo, no modo local, ou o que ainda não tinha sido enviado, no modo com Firebase.

**Por isso, configure a chave antes do primeiro uso de verdade** (veja o fim da página).

## iPhone 16

A Apple não permite baixar e instalar um arquivo como no Android. Há três opções. A versão para iPhone **ainda não foi compilada nem testada**: isso exige um Mac ou a tarefa **iOS** do GitHub Actions.

### Opção 1: TestFlight (recomendada)
TestFlight é o app da Apple para distribuir versões de teste.

- **Precisa de:** conta Apple Developer paga, de US$ 99 por ano (o valor em reais aparece na inscrição), e um Mac com Xcode 26 ou mais novo para assinar e enviar. A tarefa do GitHub deste projeto só confere se compila; ela não assina nem envia.
- **Como fica para quem usa:** a pessoa instala o TestFlight, aceita o convite e toca em **Instalar**.
- **Validade:** cada versão funciona por até 90 dias após o envio. Depois é preciso enviar outra.
- **Convites:** até 100 pessoas da equipe, sem revisão da Apple, ou até 10.000 convidados externos, com revisão da primeira versão. Para o iPhone de casa, o caminho da equipe é o mais rápido.

### Opção 2: instalar pelo Mac, de graça
Serve para testar, não para o dia a dia.

1. Em um Mac com Xcode e Flutter, abra `ios/Runner.xcworkspace`.
2. Em **Signing & Capabilities**, entre com uma conta Apple comum e escolha o *Personal Team*. Se o identificador `br.com.vamosascompras.app` for recusado, use outro. Com o Firebase configurado, o identificador do app iOS cadastrado lá precisa acompanhar a troca.
3. Ligue o iPhone por cabo e ative o **Modo de Desenvolvedor** em *Ajustes > Privacidade e Segurança*.
4. No terminal, rode `flutter run --release`.
5. Se o iPhone pedir, autorize o desenvolvedor em *Ajustes > Geral > VPN e Gerenciamento de Dispositivo*.

**Limite:** o app para de abrir depois de **7 dias** e precisa ser instalado de novo pelo Mac. São no máximo 3 aparelhos e 3 apps por aparelho.

### Opção 3: versão web na tela inicial
Alguém precisa antes publicar a versão web em um endereço `https`. **Isso ainda não foi feito.** Depois:

1. No iPhone, abra o endereço no **Safari**.
2. Toque em **Compartilhar > Adicionar à Tela de Início**.
3. Deixe **Abrir como App** ligado e confirme.

O que muda em relação ao app instalado:
- **Não lê o cupom fiscal pela foto.** O leitor de texto usado (ML Kit) só existe para Android e iPhone nativos.
- O leitor de código de barras depende do navegador e não foi testado no iPhone.
- **Sem internet é menos confiável.** Não conte com ela para abrir o app dentro do mercado sem sinal.
- O iPhone pode apagar dados guardados por sites. Se os apps na tela inicial escapam da limpeza após 7 dias sem uso é **(não confirmado)**. Use a versão web **somente com o Firebase configurado**.

## Para quem cuida do projeto

### Chave de assinatura do Android
Crie uma única vez, em um computador com Java:

```
keytool -genkeypair -v -keystore vamos-release.jks -alias vamos -keyalg RSA -keysize 4096 -validity 10000
```

Guarde o arquivo e as senhas em dois lugares seguros. **Quem perde a chave não consegue mais atualizar o app instalado.** Nunca envie esses arquivos ao GitHub; o `.gitignore` já os exclui.

Para gerar no computador, crie `android/key.properties` (o caminho é relativo à pasta `android/`):

```
storeFile=vamos-release.jks
storePassword=...
keyAlias=vamos
keyPassword=...
```

Para gerar no GitHub, em *Settings > Secrets and variables > Actions > Secrets*:

| Secret | Conteúdo |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | resultado de `base64 -w0 vamos-release.jks` (no Mac, `base64 -i vamos-release.jks`) |
| `ANDROID_KEYSTORE_PASSWORD` | senha do arquivo |
| `ANDROID_KEY_ALIAS` | `vamos` |
| `ANDROID_KEY_PASSWORD` | senha da chave |

Com só parte dos valores, a geração para com erro. Pull requests nunca recebem a chave, então o APK deles não serve para atualizar o app de uso diário.

### Firebase
Na mesma página, aba **Variables**: `FIREBASE_API_KEY`, `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_APP_ID_ANDROID` e `FIREBASE_APP_ID_IOS`. Preencha todos: configuração pela metade faz o app mostrar erro ao abrir.

Para gerar no computador, ponha os mesmos nomes em `firebase.env.json` (já ignorado pelo git), incluindo `FIREBASE_APP_ID_WEB` para a versão web:

```
flutter build apk --release --split-per-abi --target-platform android-arm64 --dart-define-from-file=firebase.env.json
flutter build web --release --dart-define-from-file=firebase.env.json
```

Use sempre `--split-per-abi`: sem ele o APK quase dobra de tamanho, e trocar de modo entre uma versão e outra pode fazer o Android recusar a atualização.

### Detalhes do iPhone
- Versão mínima: iOS 15, exigida pelo Firebase e pelo ML Kit.
- Na primeira compilação, `ios/copy_mlkit_models.sh` baixa o modelo de leitura do cupom (cerca de 0,6 MB) e confere a integridade. Precisa de internet. Ao atualizar `google_mlkit_text_recognition`, confira a versão nesse arquivo.
- **Simulador:** a versão do ML Kit usada declara suporte a simuladores em Mac com chip Apple, então não há exclusão de `arm64` no projeto. Isso não foi testado aqui. Leitura de cupom e câmera devem ser validadas em um iPhone de verdade.
- A tarefa **iOS** roda à mão (*Actions > iOS > Run workflow*) ou quando um pull request mexe em `ios/`, `pubspec.*` ou nela mesma. Em repositório privado, minutos de macOS custam bem mais que os de Linux.

## Fontes
- Apple: [limites da conta gratuita](https://developer.apple.com/support/compare-memberships/), [inscrição e preço](https://developer.apple.com/programs/enroll/), [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview), [versão do Xcode exigida](https://developer.apple.com/news/upcoming-requirements/)
- Google: [verificação de desenvolvedores](https://developer.android.com/developer-verification/guides), [fluxo avançado](https://android-developers.googleblog.com/2026/03/android-developer-verification.html)
- Xiaomi: [instalar apps desconhecidos](https://www.mi.com/ng/support/faq/details/KA-06974/)
- MacRumors: [apps web no iOS 26](https://www.macrumors.com/how-to/save-safari-bookmark-web-app-iphone-home-screen/)
