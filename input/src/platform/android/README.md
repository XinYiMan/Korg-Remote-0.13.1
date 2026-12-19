# Android

## Android come computer controllante

Implementato in `KorgInputAndroid.pas` (Pascal puro, testato):

```pascal
// da JNI, in onKeyDown/onKeyUp della View che mostra il desktop remoto
K := KIAndroidKeyEvent(action, keyCode, metaState, unicodeChar, repeatCount, scanCode);
Sender.SendKey(K);
// MotionEvent di mouse / touchpad
Sender.MouseMoveSurface(x, y);                         // View.InputScale per i dp
Buttons := KIAndroidButtons(event.getButtonState());
Sender.MouseWheel(KIAndroidScrollToWheel(event.getAxisValue(AXIS_VSCROLL)));
```

Il testo da tastiera software (InputConnection.commitText) va inviato con
`Sender.SendText`.

## Android come computer controllato

Un'applicazione ordinaria **non può** iniettare eventi in altre applicazioni
da codice nativo (`INJECT_EVENTS` è un permesso di firma di sistema). Questa
libreria quindi non dichiara un backend nativo Android. Le strade praticabili,
tutte in Java/Kotlin e abilitate esplicitamente dall'utente:

| Funzione | API |
|---|---|
| tocchi, click, trascinamenti | `AccessibilityService.dispatchGesture` (GestureDescription, `willContinue` da API 26 per i trascinamenti) |
| Indietro / Home / Recenti | `AccessibilityService.performGlobalAction` |
| testo | `AccessibilityNodeInfo.ACTION_SET_TEXT` sul campo con focus, oppure IME |
| tasti | `InputMethodService.getCurrentInputConnection().sendKeyEvent` (l'app deve essere l'IME attivo) |

Collegamento: implementare le callback di `TKIExternalCallbacks` (JNI → Java)
e installarle con `KISetExternalCallbacks`; il receiver userà il backend
`external`. Le coordinate arrivano in pixel fisici del display; il campo
`NativeCode` dei tasti contiene già il `KEYCODE_*` Android.

Monitor: restituire un solo monitor con larghezza/altezza in pixel, scala =
`DisplayMetrics.density` e orientamento dalla rotazione del display.
