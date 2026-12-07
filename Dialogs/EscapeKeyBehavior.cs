using System;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;

namespace MenuProUI.Dialogs;

internal static class EscapeKeyBehavior
{
    public static void Attach(Window window, Action close)
    {
        window.AddHandler(InputElement.KeyDownEvent, (_, e) =>
        {
            if (e.Key != Key.Escape) return;
            e.Handled = true;
            close();
        }, RoutingStrategies.Tunnel, handledEventsToo: true);

        window.AddHandler(InputElement.KeyDownEvent, (_, e) =>
        {
            if (e.Key != Key.Escape) return;
            e.Handled = true;
            close();
        }, RoutingStrategies.Bubble);
    }
}
