using System;
using System.IO;
using System.Threading;
using System.Windows.Forms;

namespace ViceRadioWin
{
    internal static class Program
    {
        private const string MutexName = "Local\\ViceRadioWin_SingleInstance_Mutex";
        private const string WakeEventName = "Local\\ViceRadioWin_Wake_Event";

        [STAThread]
        private static void Main(string[] args)
        {
            NativeShell.EnablePerMonitorDpiAwareness();

            bool createdNew;
            using (Mutex mutex = new Mutex(true, MutexName, out createdNew))
            {
                if (!createdNew)
                {
                    // Signal existing running instance to show the HUD!
                    try
                    {
                        using (EventWaitHandle wake = EventWaitHandle.OpenExisting(WakeEventName))
                        {
                            wake.Set();
                        }
                    }
                    catch { }
                    return;
                }

                bool startMinimized = false;
                for (int i = 0; i < args.Length; i++)
                {
                    if (args[i].Equals("--minimized", StringComparison.OrdinalIgnoreCase))
                    {
                        startMinimized = true;
                    }
                }

                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);

                string appDir = AppDomain.CurrentDomain.BaseDirectory;
                OverlayForm form = new OverlayForm(appDir, startMinimized);

                EventWaitHandle wakeEvent = new EventWaitHandle(false, EventResetMode.AutoReset, WakeEventName);
                Thread wakeThread = new Thread(delegate()
                {
                    while (true)
                    {
                        try
                        {
                            wakeEvent.WaitOne();
                            if (form.IsDisposed) break;
                            form.ShowHud(true, Screen.FromPoint(NativeShell.GetMousePosition()));
                        }
                        catch { break; }
                    }
                });
                wakeThread.IsBackground = true;
                wakeThread.Start();

                Application.Run(form);
                try { wakeEvent.Close(); } catch { }
            }
        }
    }
}
