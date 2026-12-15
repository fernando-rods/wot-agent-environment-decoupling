# Vocabulário de domínio — iluminação

Namespace local ilustrativo: `https://example.org/wot/room#` (`room`).
Este vocabulário é um contrato semântico do domínio, não uma ontologia publicada ou um mecanismo de inferência RDF. O interpretador resolve os prefixos de `@context` para comparar IRIs.

| Termo | Categoria | Significado |
|---|---|---|
| `room:LightDevice` | Thing | Recurso relacionado à iluminação |
| `room:Illuminance` | Property | Iluminância em lx |
| `room:LightState` | Property | Estado lógico `on` / `off` da saída de iluminação |
| `room:SetLightState` | Action | Solicita `on` ou `off` |
| `room:LowIlluminance` | Event | Entrada em zona de iluminância abaixo de 100 lx |
| `room:HighIlluminance` | Event | Entrada em zona de iluminância acima de 800 lx |

O agente possui regras de domínio para `light_on` e `light_off`, que associam os tipos de ação e propriedade aos valores desejados. Os identificadores concretos de Things e affordances são obtidos das TDs. O tipo de Thing é informativo nesta implementação; a seleção considera o tipo das affordances e a compatibilidade dos valores.

O vínculo causal entre atuador e observador é pressuposto no ambiente de uma única sala. O vocabulário não representa esse vínculo explicitamente. Ambiguidade de candidatos não é resolvida automaticamente.
