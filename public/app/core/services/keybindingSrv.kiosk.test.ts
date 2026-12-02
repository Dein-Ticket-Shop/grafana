import { BehaviorSubject } from 'rxjs';

import { locationService } from '@grafana/runtime';
import { type AppChromeService } from 'app/core/components/AppChrome/AppChromeService';
import { KioskMode } from 'app/types/dashboard';

import { KeybindingSrv } from './keybindingSrv';

jest.mock('@grafana/assistant', () => ({
  toggleAssistant: jest.fn(),
  isAssistantAvailable: () => ({ subscribe: () => ({ unsubscribe: jest.fn() }) }),
}));
jest.mock('app/dev-utils', () => ({ toggleMockApiAndReload: jest.fn(), togglePseudoLocale: jest.fn() }));

// Guards the Dein-Ticket-Shop fork patch (fix(kiosk): Esc does not leave kiosk mode).
// Upstream's Esc handler calls chromeService.exitKioskMode(), which drops ?kiosk and shows
// the whole dashboard. Kept separate from upstream tests to avoid conflicts on rebase.
function setup(url: string) {
  locationService.push(url);
  const exitKioskMode = jest.fn();
  const chrome = {
    state: new BehaviorSubject({ kioskMode: KioskMode.Full }),
    exitKioskMode,
  } as unknown as AppChromeService;
  new KeybindingSrv(locationService, chrome).clearAndInitGlobalBindings({ path: '/d/:uid', component: () => null });
  return { exitKioskMode };
}

function pressEsc() {
  document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', keyCode: 27, which: 27, bubbles: true }));
}

describe('Esc in kiosk mode (Dein-Ticket-Shop fork)', () => {
  it('stays in kiosk mode and keeps ?kiosk in the URL', () => {
    const { exitKioskMode } = setup('/d/abc?kiosk=1');
    pressEsc();
    expect(exitKioskMode).not.toHaveBeenCalled();
    expect(locationService.getSearchObject().kiosk).toBe('1');
  });

  it('still closes the panel inspector', () => {
    const { exitKioskMode } = setup('/d/abc?kiosk=1&inspect=2');
    pressEsc();
    expect(locationService.getSearchObject().inspect).toBeUndefined();
    expect(locationService.getSearchObject().kiosk).toBe('1');
    expect(exitKioskMode).not.toHaveBeenCalled();
  });
});
