import { CONFIG_VERSION_LINE } from '../../../tools/lib/ingame-config.ts';

/** Text of the run `config.ini`: the version marker first, then only keys the game itself writes. */
export function runConfigIniText(readData: string, writeData: string, displayScale: number): string {
  return `${CONFIG_VERSION_LINE}
[path]
read-data=${readData}
write-data=${writeData}

[general]
locale=en

[other]
enable-blueprint-storage-cloud-sync=false

[interface]
ui-scale-mode=manual-pixels
custom-ui-scale=${displayScale}
`;
}
