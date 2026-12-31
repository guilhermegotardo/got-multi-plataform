# U-Boot: como o sistema A ou B é escolhido

O que o projeto acrescentou ao boot do target `rpi3` para iniciar um dos dois
sistemas do cartão. O desenho das partições está em
[particionamento-ab.md](particionamento-ab.md).

## 1. A ideia

Uma única variável do U-Boot decide tudo:

| `got_part` | Partição | Sistema |
|---|---|---|
| `2` | `mmcblk0p2` | A (padrão) |
| `3` | `mmcblk0p3` | B |

O valor é o próprio número da partição. A 1 é a de boot, por isso os sistemas
começam na 2.

O script não decide se um sistema está bom ou ruim: ele inicia a partição
indicada. Não há retorno automático para o outro sistema.

## 2. A sequência de boot

```
 firmware da GPU     lê config.txt e cmdline.txt em p1
        │            carrega o kernel8.img, que na verdade é o U-Boot
        │
 U-Boot              lê as variáveis salvas em p1 (uboot.env)
        │            espera 2 s por uma tecla e roda "bootflow scan"
        │
 boot.scr            encontrado em p1; é o nosso script
        │            lê got_part e carrega /boot/Image de p2 ou p3
        │
 kernel              monta como raiz a partição indicada em root=
```

## 3. Os arquivos

Em `layers/meta-got/dynamic-recipes/meta-raspberrypi/recipes-bsp/rpi-u-boot-scr`:

| Arquivo | Função |
|---|---|
| `rpi-u-boot-scr.bbappend` | faz a receita do `meta-raspberrypi` usar o nosso script |
| `files/raspberrypi3-64/boot.cmd.in` | o script |

A pasta `dynamic-recipes/meta-raspberrypi` só é lida quando a camada
`meta-raspberrypi` está no build. No target `qemu` ela é ignorada.

O `.bbappend` tem uma única linha de código:

```bitbake
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
```

Ela põe a nossa pasta `files` antes da original na busca. Como o script está em
uma subpasta com o nome da máquina, só substitui o original na `raspberrypi3-64`.

### Do `boot.cmd.in` ao `boot.scr`

A receita troca os marcadores `@@...@@` e o `mkimage` converte o texto para o
formato que o U-Boot executa:

| Marcador | Valor no `rpi3` |
|---|---|
| `@@KERNEL_IMAGETYPE@@` | `Image` |
| `@@KERNEL_BOOTCMD@@` | `booti` |
| `@@RPI_SET_FDT_HIGH@@` | `1` |

## 4. O script, parte por parte

### Ler a linha de comando do firmware

```
fdt addr ${fdt_addr} && fdt get value bootargs /chosen bootargs
```

O firmware da GPU junta os próprios parâmetros com o `cmdline.txt` e guarda o
resultado no device tree, em `/chosen`. Esta linha copia esse texto para a
variável `bootargs`. Ele ainda não tem `root=`.

### Definir o padrão

```
if test -z "${got_part}"; then
    env delete devtype devnum distro_bootpart prefix
    setenv got_part 2
    saveenv
fi
```

Só roda quando `got_part` está vazia: em um cartão novo, ou com um `uboot.env`
antigo que não tinha a variável.

- `env delete` remove variáveis que o `bootflow scan` cria a cada boot. Sem isso,
  o `saveenv` as gravaria junto.
- `setenv` escolhe o sistema A.
- `saveenv` grava o `uboot.env` em `p1`. Assim o `fw_printenv` e o `fw_setenv`
  encontram o arquivo no Linux.

Nos outros boots nada é gravado.

### Proteger o device tree

```
if test @@RPI_SET_FDT_HIGH@@ = 1; then setenv fdt_high ${fdt_addr}; fi
```

Esta linha já existia no script original. Ela limita até onde o U-Boot pode
colocar o device tree na memória, para não cair na área reservada pelo kernel
(CMA).

### Informar a raiz

```
setenv bootargs "${bootargs} root=/dev/mmcblk0p${got_part}"
```

Com `got_part=3`, acrescenta `root=/dev/mmcblk0p3`. É isso que aparece em
`/proc/cmdline`.

### Carregar e iniciar o kernel

```
load mmc 0:${got_part} ${kernel_addr_r} /boot/Image && booti ${kernel_addr_r} - ${fdt_addr}
```

(já com os marcadores trocados)

- `load mmc 0:3` lê da partição 3 do cartão. O `load` aceita FAT e ext4; o
  script original usava `fatload`, que só lê FAT.
- `${kernel_addr_r}` é o endereço de memória onde o kernel é colocado.
- `&&` só segue se a leitura deu certo.
- `booti` inicia um kernel ARM de 64 bits. O `-` indica que não há initramfs, e
  `${fdt_addr}` é o device tree entregue pelo firmware.

O kernel e a raiz usam a mesma variável, então vêm sempre do mesmo sistema.

## 5. O que mudou em relação ao original

| | Original | GOT |
|---|---|---|
| kernel | na partição FAT | dentro de cada sistema |
| `root=` | fixo no `cmdline.txt` | acrescentado pelo script |
| escolha do sistema | não existe | `got_part` |
| criação do `uboot.env` | quando o arquivo não existe | quando `got_part` está vazia |

## 6. O `uboot.env`

É um arquivo de 16 KB (`0x4000`) em `p1`, compartilhado pelos dois sistemas. O
U-Boot e o Linux leem e gravam o mesmo arquivo:

| Lado | Onde está configurado |
|---|---|
| U-Boot | opções `CONFIG_ENV_FAT_*` e `CONFIG_ENV_SIZE` |
| Linux | `/etc/fw_env.config`: `/boot/uboot.env 0x0000 0x4000` |

Os dois tamanhos precisam ser iguais. O arquivo tem um checksum; se ele não
conferir, o U-Boot ignora o conteúdo e usa os valores de fábrica. Nesse caso
`got_part` volta a ser `2`.

Só existe uma cópia do arquivo. Faltar energia durante a gravação pode
corrompê-lo.

## 7. Usar

No Linux:

```bash
fw_printenv got_part
fw_setenv got_part 3 && reboot
```

Na serial, apertando uma tecla durante a contagem:

```
setenv got_part 3; boot            # só neste boot
setenv got_part 3; saveenv; boot   # permanente
```

Em um cartão novo, o `printenv` ainda não mostra `got_part` antes do primeiro
boot: quem cria a variável é o `boot.scr`.

## 8. Quando algo dá errado

| Sintoma | Motivo provável | O que fazer |
|---|---|---|
| `Unable to read "uboot.env"` | cartão novo | nada; o arquivo é criado no primeiro boot |
| `Card did not respond to voltage select! : -110` | o segundo controlador não tem cartão | nada |
| `EFI boot manager: Cannot load any image` | o U-Boot tenta EFI antes do script | nada |
| o kernel não é carregado | `got_part` inválida ou sistema sem `/boot/Image` | `setenv got_part 2; saveenv; boot` na serial |
| o kernel inicia, mas o sistema não sobe | sistema com defeito | escolher o outro pela serial |

## 9. Alterar o script

Edite o `boot.cmd.in` e gere só o `boot.scr`:

```bash
source ./setup-target-env rpi3
bitbake rpi-u-boot-scr
```

O arquivo sai em `tmp/deploy/images/raspberrypi3-64/boot.scr`, dentro do
diretório de build. Dá para copiá-lo para o Pi sem regravar o cartão:

```bash
scp tmp/deploy/images/raspberrypi3-64/boot.scr root@IP_DO_PI:/boot/
ssh root@IP_DO_PI "sync; reboot"
```

O `boot.scr` é compartilhado: um erro nele impede o boot dos dois sistemas.
Tenha a serial ligada ao testar, e guarde uma cópia do anterior.
