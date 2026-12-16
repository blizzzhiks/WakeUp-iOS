import Foundation
import Network
import WidgetKit

final class Relay {
    private var server: NWListener?
    private var payload: Data?
    private var listening = false
    private var refresh: DispatchWorkItem?
    private var expire: DispatchWorkItem?
    func publish(_ bytes:Data, status:@escaping (String)->Void) {
        LocalSync.queue.async { [self] in
            payload = bytes
            expire?.cancel()
            let stop = DispatchWorkItem { [weak self] in
                self?.server?.cancel()
                self?.server = nil
                self?.listening = false
                self?.payload = nil
            }
            expire = stop
            LocalSync.queue.asyncAfter(deadline:.now()+45,execute:stop)
            if server == nil {
                do {
                    server = try LocalSync.listen(payload:{ [weak self] in self?.payload },ready:{ [weak self] ok in
                        self?.listening = ok
                        if ok { self?.reload() }
                        else {
                            self?.server?.cancel()
                            self?.server = nil
                            status("Канал обновления недоступен. Открой Wake Up ещё раз.")
                        }
                    },sent:{ [weak self] data in
                        if self?.payload == data {
                            status("Виджет получил данные в " + Date.now.formatted(date:.omitted,time:.shortened))
                        }
                    })
                } catch { status("Не удалось запустить обмен с виджетом.") }
            } else if listening { reload() }
        }
    }
    private func reload() {
        refresh?.cancel()
        let task = DispatchWorkItem { WidgetCenter.shared.reloadTimelines(ofKind:"UpcomingWake") }
        refresh = task
        LocalSync.queue.asyncAfter(deadline:.now()+0.3,execute:task)
    }
}
