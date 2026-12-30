# 03 — Preços e imagens

Pesquisa feita em **26/12/2026** (UTC). Região padrão: Curitiba-PR.

**Como ler os selos**
- **[V]** verificado: li a página ou recebi a resposta da API.
- **[B]** só por busca: vi o trecho ou resumo da página no buscador, sem abri-la.
- **[N]** não verificado: fonte de terceiros ou sem confirmação.

Quase todos os hosts brasileiros estavam fora do alcance deste ambiente, então o selo [B] predomina. **Nenhum preço vigente foi coletado e o app não traz preço embutido.**

## 1. Recomendação

1. **Base principal: o histórico da própria casa** (check com valor pago + cupom fiscal). É o preço real, na loja real, sem depender de terceiros.
2. **Referência externa: CSV oficial do Clique Economia**, nos Dados Abertos da Prefeitura. É a melhor fonte encontrada: oficial, gratuita e com reuso permitido.
3. **Menor Preço / Nota Paraná: só link** que abre o site ou app oficial. Integrar apenas com autorização da SEFA-PR/Celepar.
4. **Lojas e encartes: só link.** Sem raspagem.

## 2. Mercados de Curitiba

| Rede | Site | Tipo | Observação |
|---|---|---|---|
| Condor | condor.com.br | supermercado | Site citado pelo Tiendeo; 26 lojas na cidade [B] |
| Super Muffato | supermuffato.com.br | supermercado | Loja online e página `/ofertas`; 16 lojas [B] |
| Festval | festval.com | supermercado | Loja online; rede com mais lojas na cidade [B] |
| Angeloni | super.angeloni.com.br | supermercado | Loja online atende Curitiba; 3 lojas [B] |
| Jacomar | jacomar.com.br | supermercado | Site citado pela imprensa; 11 lojas [B] |
| Carrefour | mercado.carrefour.com.br | supermercado | Loja online. Champagnat teve fechamento anunciado para 30/04/2026; restariam Cabral e Portão [B] |
| Atacadão | atacadao.com.br | atacarejo | Loja online e folhetos `/folheto/…`; 10 lojas [B] |
| Assaí | assai.com.br | atacarejo | Página `/cidades/curitiba` [B] |
| Max Atacadista | maxatacadista.com.br | atacarejo | Grupo Muffato; site citado pela imprensa [B] |
| **Fort Atacadista** | fortatacadista.com.br | atacarejo | **Fora do JSON:** nenhuma loja em Curitiba encontrada [B] |

Contagem de lojas: ranking da Banda B (jun/2026). "Site confirmado" aqui significa domínio indexado pelo buscador (Muffato, Festval, Angeloni, Carrefour, Atacadão, Assaí) ou citado por terceiros (Condor, Jacomar, Max). Falta abrir cada um.

### Posicionamento de preço (só o que tem fonte)

- Plural, 10/03/2026, com dados do Disque Economia de 09/03/2026 (2.663 cotações, 567 produtos, 15 mercados): menor preço médio no **Atacadão Capão Raso**, seguido pelo Supermercado Triunfo [B].
- Plural, 14/03/2026, coleta de 13/03: cesta analisada mais barata no **Atacadão Bairro Alto** [B].
- **Limites:** preço médio por loja depende de quais produtos foram cotados. O retrato é de março e por unidade; não autoriza dizer que uma rede é "a mais barata".
- Não achei pesquisa do Procon-PR comparando redes de Curitiba em 2026.
- A Prefeitura também aponta os **Armazéns da Família** como opção barata, mas o acesso tem regras próprias, não verificadas aqui.

**No app:** não mostrar ranking fixo. Calcular a partir do histórico e do CSV, sempre com loja e data.

## 3. Fontes de preço

| Fonte | Natureza | Uso no app |
|---|---|---|
| Histórico da casa | Dado próprio | **Principal** |
| Clique Economia (CSV) | **Oficial, dado aberto** | **Sim**, via servidor |
| Menor Preço (site/app) | Oficial, para consulta por pessoas | Só link |
| Menor Preço `/api/v1/produtos` | **Não documentada oficialmente, frágil** | Não, sem autorização |
| Lojas online | Privadas | Só link |
| Agregadores (Tiendeo etc.) | Privados | Só link |

### Clique Economia (sucessor do Disque Economia desde 2021)
- Coleta diária de cerca de 700 itens em supermercados médios e grandes, por equipes da Prefeitura [B].
- Conjunto de dados: <https://dadosabertos.curitiba.pr.gov.br/conjuntodado/detalhe/?chave=245ef1b9-f82a-42ed-a711-1dec4ccd4be1>
- Colunas: data, código da empresa, rede, endereço, categoria, código e descrição do produto, `preco_regular`, `preco_atacado`, `preco_atacado_qtd`, `preco_promocao`, `preco_fidelidade` [B].
- **Atualização incerta:** último arquivo visto é de 03/11/2026 (~508 KB), mas a página inicial do portal indica 18/12/2026 [B]. Não tratar como preço do dia.
- Uso livre, inclusive comercial. As regras pedem citar órgão, portal e data de acesso [B]. A página traz selo Creative Commons, **variante não identificada**.
- Não há API (o JSON é só formato de download). O portal oferece RSYNC para sincronizar [B].
- **Pendente:** URL direta do CSV, codificação, separador e se há código de barras (não aparece no dicionário visto; o casamento deve ser por descrição).

### Menor Preço / Nota Paraná
- Serviço da SEFA-PR/Celepar; preços vindos de notas fiscais, raio de até 20 km [B].
- Não encontrei documentação oficial de API. Projetos no GitHub usam o endpoint interno; um deles relata **dados fictícios para clientes genéricos** [N].
- Um repositório transcreve cláusula do termo que veda robôs/spiders com volume inviável para uma pessoa [N]. **Ler antes de qualquer integração:** <https://menorpreco.notaparana.pr.gov.br/termo>
- Caminho correto: pedido formal à SEFA-PR/Celepar. Não simular navegador para contornar o filtro.
- Reavaliado em 30/12/2026: nada mudou. O termo continua sem ter sido lido (site fora do alcance do ambiente), e a integração segue de fora.

### Lojas
- **Carrefour:** os termos vedam mineração de dados e spiders; **raspar violaria os termos** [B].
- **Atacadão:** termos vedam uso não autorizado do conteúdo; cláusula explícita sobre robôs não localizada [B].
- **Demais:** termos não localizados. Isso não é permissão; tratar como não autorizado.

### Cupom fiscal (NFC-e)
- O QR Code do cupom paranaense leva à consulta pública da SEFA-PR [B]. A chave tem 44 dígitos.
- Preferir foto + OCR no aparelho, com revisão do usuário. Abrir a página do QR a pedido do usuário é razoável; leitura automática depende de checar termos e captcha.

## 4. Arquitetura

```
Check/cupom ──> houses/{houseId}/purchases ───────────┐
CSV Clique Economia ──> Cloud Function agendada ──────┼─> sugestão no app
  (baixa, normaliza, casa com o catálogo)             │   (preço + loja + data + fonte)
Menor Preço, lojas, encartes ──> link externo ────────┘   (sem ingestão)
```

- Segue `docs/00-arquitetura.md`: o histórico sai de `purchases`, valores em **centavos inteiros**. Os `float` do CSV são convertidos na importação.
- Proposta (ainda fora do contrato): coleção só de leitura para o CSV, com produto, loja, endereço, centavos, data da coleta e fonte.
- Comparar sempre por unidade-base (R$/kg, R$/L), com a loja como chave, não só a rede.
- Cada preço mostra a idade. Sugestão: esmaecer após 30 dias e não usar em totais após 90.
- O CSV é baixado uma vez no servidor; o celular lê do Firestore, que já funciona offline.
- Função agendada com saída para a internet exige o plano Blaze do Firebase; confirmar custo. Alternativa: importação manual periódica.
- Sem dado, exibir "sem preço ainda". Nunca estimar em silêncio.

### O que existe nesta versão (`lib/features/prices/`)

- **`price_stats.dart`:** último, menor, mediana e variação por produto, mercado e unidade (só unidades iguais). Compara mercados sobre os mesmos itens, com preços de até 90 dias. O que falta aparece como cobertura, sem estimativa.
- **`prices_view.dart`:** aba de preços e links externos.
- **`product_image_service.dart`:** foto do Open Food Facts por nome, só a pedido do usuário. O nome digitado sai do aparelho. Testado ao vivo em 27/12/2026: quando responde, traz produtos brasileiros, mas **o site recusa (503) parte das buscas por nome de quem não tem conta**, de propósito, para conter robôs. O app não insiste e avisa. A consulta por código de barras respondeu nos dois produtos testados.
- **Próximo passo, fora desta versão:** importar o CSV do Clique Economia conforme o diagrama acima, depois de validar URL, formato e licença.

## 5. Imagens

Ordem sugerida: **emoji do catálogo** (offline, sem licença a tratar) → foto da família → Open Food Facts por código de barras → foto genérica do Commons/Openverse, escolhida à mão e empacotada no app.

| Fonte | Endpoint | Licença | Cuidados |
|---|---|---|---|
| Open Food Facts | `GET world.openfoodfacts.org/api/v2/product/{ean}.json?fields=product_name,image_front_small_url` [N]; existe v3 `/api/v3/product/{code}` [B] | Fotos CC BY-SA; base ODbL; conteúdos DbCL [B] | Marca e arte da embalagem podem ter outros direitos |
| Wikimedia Commons | `commons.wikimedia.org/w/api.php?action=query&generator=search&gsrnamespace=6&prop=imageinfo&iiprop=url\|extmetadata&iiurlwidth=250` [V] | Por arquivo | Hotlink é possível, mas não recomendado [V] |
| Openverse | `api.openverse.org/v1/images/?q=…&license=cc0,pdm` [V] | Por arquivo | É um índice; a imagem fica em outro host |

- **Open Food Facts:** 100 req/min para leitura de produto, por usuário em app móvel; `User-Agent` próprio obrigatório [B]. Busca: 10 req/min [N]; não usar para autocompletar. Creditar com link e citar a licença. Manter dados OFF separados dos nossos, por causa do compartilhamento pela mesma licença da ODbL.
- **Commons:** campos úteis em `extmetadata`: `Artist`, `Credit`, `LicenseShortName`, `LicenseUrl`, `AttributionRequired` [V]. Miniaturas vieram de `thumb.wikimedia.org` [V]. Larguras padrão: 120, 250, 330, 500 [B]. Enviar `User-Agent` identificado; há limites globais desde 2026 [B].
- **Openverse:** devolve `license`, `license_url`, `creator`, `attribution` e `thumbnail` no próprio host [V]. Uso anônimo tem limite; excesso retorna 429; raspar o catálogo é vedado [B]. Conferir a licença na página de origem.
- Usar preferencialmente CC0/domínio público. **Evitar NC e ND.** Para CC BY/BY-SA, guardar `autor, licenca, licencaUrl, origemUrl` e exibir em "Créditos das imagens".
- Não usar fotos dos sites de mercados nem do Google Imagens.

## 6. Arquivos de dados

- `assets/data/catalogo.json`: 182 produtos, sem preço. Curadoria própria (nomes, unidades e sinônimos regionais como "vina" e "mimosa"); não vem de base externa.
- `assets/data/mercados.json`: 9 redes da tabela acima. "Cidade" indica atuação, não sede.
- `unidade` é a unidade padrão de compra e deve ser editável pelo usuário.

## 7. Pendências

1. Liberar `dadosabertos.curitiba.pr.gov.br`, baixar o CSV e validar colunas, atualização e licença.
2. Ler o termo do Menor Preço e decidir sobre o pedido à SEFA-PR/Celepar.
3. Testar o Open Food Facts com códigos de barras brasileiros (cobertura não medida).
4. Abrir os 9 sites de mercados e conferir redirecionamentos.

## 8. Fontes (consultadas em 26/12/2026)

- Clique Economia: [conjunto](https://dadosabertos.curitiba.pr.gov.br/conjuntodado/detalhe/?chave=245ef1b9-f82a-42ed-a711-1dec4ccd4be1), [regras](https://dadosabertos.curitiba.pr.gov.br/informacoes/regrasutilizacao/5), [FAQ](https://dadosabertos.curitiba.pr.gov.br/informacoes/perguntasfrequentes), [serviço](https://www.curitiba.pr.gov.br/servicos/clique-economia-site/751)
- Plural: [ranking, 10/03/2026](https://www.plural.jor.br/curitiba/supermercados-mais-baratos-curitiba-pesquisa-precos-disque-economia/), [comparador, 14/03/2026](https://www.plural.jor.br/comparador-precos-supermercados-curitiba/)
- Redes: [Banda B, ranking de lojas](https://www.bandab.com.br/curitiba/quais-supermercados-tem-mais-lojas-em-curitiba-veja-o-ranking-das-redes/amp/), [Giro News, Carrefour](https://gironews.com/supermercado/carrefour-anuncia-fechamento-de-hipermercado-em-curitiba-pr/), [Fort, novidades](https://www.fortatacadista.com.br/novidades/)
- Menor Preço: [termo](https://menorpreco.notaparana.pr.gov.br/termo), [página oficial](https://www.notaparana.pr.gov.br/Pagina/Aplicativo-Menor-Preco), [projeto de terceiros](https://github.com/ThalassicRaysOfTheAphoticSunset/mise-en-prato)
- Termos: [Mercado Carrefour](https://mercado.carrefour.com.br/institucional/termos-de-uso), [Atacadão](https://www.atacadao.com.br/institucional/termos)
- NFC-e: [consulta no Paraná](https://www.fazenda.pr.gov.br/servicos/Empresa/Documentos-fiscais-eletronicos/Consultar-NFC-e-nota-fiscal-do-consumidor-eletronica-gzNEE1NO)
- Imagens: [OFF, termos](https://world.openfoodfacts.org/terms-of-use), [OFF, API](https://openfoodfacts.github.io/openfoodfacts-server/api), [Commons, reuso](https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia), [Commons, API](https://commons.wikimedia.org/wiki/Commons:API/MediaWiki), [Wikimedia, miniaturas](https://www.mediawiki.org/wiki/Common_thumbnail_sizes), [Openverse, limites](https://wordpress.github.io/openverse-api/reference/api/authentication_and_throttling.html)
