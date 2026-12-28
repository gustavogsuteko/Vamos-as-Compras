# Ligar o app à nuvem (Firebase)

Sem este passo o app funciona, mas os dados ficam só em um aparelho. Com ele, dois ou mais celulares da casa enxergam a mesma despensa e a mesma lista. Você precisa de uma conta Google e de um computador. O plano gratuito (**Spark**) não pede cartão.

## 1. Criar o projeto
1. Abra <https://console.firebase.google.com> e entre com sua conta Google.
2. Clique em **Criar um projeto** e dê um nome, por exemplo `vamos-as-compras`.
3. O Google Analytics é opcional. Pode desligar.

## 2. Ativar o login
1. No menu, abra **Authentication** e clique em **Vamos começar**.
2. Em **Método de login**, escolha **E-mail/senha**, ative a primeira opção e salve. Deixe desligada a opção "link do e-mail".

## 3. Criar o banco de dados
1. No menu, abra **Firestore Database** e clique em **Criar banco de dados**.
2. Mantenha o nome `(default)`. Se houver escolha de edição, use **Standard**.
3. Em local, escolha **southamerica-east1 (São Paulo)**. Isso não pode ser mudado depois.
4. Escolha **modo de produção**. Não use o "modo de teste": ele deixa os dados abertos.

## 4. Publicar as regras de segurança
As regras garantem que só quem é da casa vê os dados dela. **Sem este passo o app não consegue salvar nada.**

1. Abra o arquivo `firestore.rules` deste projeto e copie todo o conteúdo.
2. No Firebase, vá em **Firestore Database > Regras**, apague o que estiver lá e cole.
3. Clique em **Publicar**.

Repita sempre que esse arquivo mudar.

Quem prefere o terminal pode usar (com Node.js instalado), na pasta do projeto:

```
npx firebase-tools login
npx firebase-tools deploy --only firestore --project ID-DO-SEU-PROJETO
```

## 5. Registrar os aplicativos
Na engrenagem, abra **Configurações do projeto > Geral > Seus apps** e adicione os que for usar:

| Tipo | O que informar |
|---|---|
| Android | nome do pacote `br.com.vamosascompras.app` |
| iOS | ID do pacote (Bundle ID) `br.com.vamosascompras.app` |
| Web | um apelido qualquer |

O Firebase vai oferecer arquivos para baixar (`google-services.json`, `GoogleService-Info.plist`) e trechos de código. **Pode pular tudo isso:** este app não usa esses arquivos.

## 6. Anotar os valores
Ainda em **Configurações do projeto**, copie:

| Nome usado pelo app | Onde fica |
|---|---|
| `FIREBASE_PROJECT_ID` | Geral, "ID do projeto" |
| `FIREBASE_API_KEY` | no app Web, campo `apiKey` |
| `FIREBASE_MESSAGING_SENDER_ID` | no app Web, campo `messagingSenderId` |
| `FIREBASE_APP_ID_ANDROID` | no app Android, "ID do app" |
| `FIREBASE_APP_ID_IOS` | no app iOS, "ID do app" |
| `FIREBASE_APP_ID_WEB` | no app Web, campo `appId` |

Registre o app Web mesmo que só vá usar celulares: é nele que os campos aparecem com mais clareza. Do ID do app, só é obrigatório o da plataforma que você vai gerar.

Esses valores identificam o projeto e vão dentro do aplicativo; não são senhas. O que protege os dados é o login e as regras do passo 4. Nunca coloque no projeto uma "chave privada" de **Contas de serviço**: essa, sim, é secreta e o app não precisa dela.

## 7. Gerar o app com os valores
Crie, fora do repositório, um arquivo `firebase.env` (troque pelos seus valores):

```
FIREBASE_API_KEY=valor
FIREBASE_PROJECT_ID=valor
FIREBASE_MESSAGING_SENDER_ID=valor
FIREBASE_APP_ID_ANDROID=valor
FIREBASE_APP_ID_IOS=valor
FIREBASE_APP_ID_WEB=valor
```

E use-o ao rodar ou gerar:

```
flutter run --dart-define-from-file=/caminho/firebase.env
flutter build apk --dart-define-from-file=/caminho/firebase.env
```

Sem nenhum valor, o app entra no modo local. Com valores pela metade, ele avisa o que falta em vez de guardar os dados só no aparelho sem você perceber.

## 8. Conferir com dois celulares
1. No primeiro: crie a conta, crie a casa e gere um convite (vale 48 horas).
2. No segundo: crie outra conta e entre com o código. Isso precisa de internet.
3. Adicione um item em um celular e veja aparecer no outro.
4. Ligue o modo avião em um deles, marque itens e desligue. As marcações devem chegar ao outro.

O código serve para uma pessoa, por 48 horas. Quem o receber consegue entrar na casa, então mande só para a família. Dá para cancelar o convite na aba Casa; gerar outro também cancela o anterior. Ali mesmo, quem criou a casa remove pessoas, e os demais podem sair.

## 9. Fechar a porta para estranhos
Depois que todos da casa tiverem conta, abra **Authentication > Configurações > Ações do usuário**:
1. Desmarque **Ativar criação (inscrição)**. Ninguém de fora cria conta nem gasta a cota gratuita. Para incluir alguém no futuro, ligue de novo por alguns minutos.
2. Deixe marcada a **Proteção contra enumeração de e-mails**, que impede descobrir quem tem conta.

## 10. Site para usar no computador ou no iPhone
O site é o mesmo app, com a mesma conta e os mesmos dados. Só a leitura do cupom por foto fica de fora. A publicação é automática e gratuita, pelo GitHub Pages:

1. No Firebase, registre o app **Web** (passo 5). Não marque "Firebase Hosting".
2. No GitHub, abra o repositório em **Settings > Secrets and variables > Actions > Variables** e crie a variável `FIREBASE_WEB_ENV`, com os valores do app Web neste formato:
   `{"FIREBASE_API_KEY":"valor","FIREBASE_PROJECT_ID":"valor","FIREBASE_MESSAGING_SENDER_ID":"valor","FIREBASE_APP_ID_WEB":"valor"}`
3. Em **Settings > Pages > Source**, escolha **GitHub Actions**.
4. Em **Actions > Site > Run workflow**, publique. Depois disso, cada mudança na `main` publica sozinha.

O endereço aparece em **Settings > Pages**. Qualquer pessoa que o conheça vê a tela de login, mas só quem é da casa vê os dados. No iPhone, abra no Safari, toque em **Compartilhar > Adicionar à Tela de Início** e entre com a conta por esse ícone: assim o Safari não apaga os dados guardados quando o site fica dias sem uso.

## Bom saber
- **Sem internet:** as alterações ficam guardadas no aparelho e seguem quando a conexão voltar. Não desinstale o app nem limpe os dados dele enquanto houver aviso de sincronização pendente.
- **Dados do modo local não sobem sozinhos** quando você liga o Firebase.
- **Limites gratuitos:** há uma cota diária de leituras e gravações. Acompanhe em **Firestore Database > Uso**.
- **Site no Firebase Hosting**, em vez do GitHub Pages: `flutter build web` com os mesmos valores e depois `npx firebase-tools deploy --only hosting --project ID-DO-SEU-PROJETO`.

## Para quem programa: testar sem projeto real
Requer Node.js 22+ e Java 21+.

```
cd tools/rules-test
npm install
npm test
```

Para simular dois celulares (dois navegadores isolados, com queda de internet) usando a camada de dados real do app, instale também o Chromium do Playwright e rode `tools/e2e/run.sh`. Ele compila em uma pasta temporária e testa a versão web; Android e iOS precisam de teste em aparelho.

Para usar o app com emuladores, rode `npx firebase-tools emulators:start --project demo-vamos-as-compras` e gere o app com `FIREBASE_PROJECT_ID=demo-vamos-as-compras`, qualquer texto nos demais valores e `FIREBASE_EMULATOR_HOST` igual ao endereço do computador.
