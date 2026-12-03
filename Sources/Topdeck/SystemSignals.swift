import AppKit
import CoreMedia
import ScreenCaptureKit
import CoreServices
import Darwin

private final class SpectrumSamples: NSObject, SCStreamOutput, SCStreamDelegate {
    let update: ([Double])->Void
    let failed: (String)->Void
    private var last = 0.0
    init(update:@escaping ([Double])->Void, failed:@escaping (String)->Void){self.update=update;self.failed=failed}
    func stream(_ stream:SCStream,didStopWithError error:Error){failed(error.localizedDescription)}
    func stream(_ stream:SCStream,didOutputSampleBuffer sample:CMSampleBuffer,of type:SCStreamOutputType) {
        guard type == .audio,sample.isValid,ProcessInfo.processInfo.systemUptime-last>0.075,
              let format=sample.formatDescription,let streamFormat=CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              streamFormat.mFormatID==kAudioFormatLinearPCM,streamFormat.mBitsPerChannel==32,
              streamFormat.mFormatFlags & kAudioFormatFlagIsFloat != 0 else{return}
        last=ProcessInfo.processInfo.systemUptime
        try? sample.withAudioBufferList {buffers,_ in
            guard let first=buffers.first,let raw=first.mData else{return}
            let count=min(1024,Int(first.mDataByteSize)/4)
            guard count>=128 else{return}
            let values=UnsafeBufferPointer(start:raw.assumingMemoryBound(to:Float.self),count:count)
            update(Self.levels(values,rate:streamFormat.mSampleRate))
        }
    }
    static func levels(_ values:UnsafeBufferPointer<Float>,rate:Double)->[Double] {
        [75.0,115,170,255,385,580,870,1310,1970,2960,4450,6700].map {frequency in
            let coefficient=2*cos(2 * .pi*frequency/rate)
            var prev=0.0,older=0.0
            for (i,v) in values.enumerated(){
                let window=0.5-0.5*cos(2 * .pi*Double(i)/Double(values.count-1))
                let current=Double(v)*window+coefficient*prev-older
                older=prev;prev=current
            }
            let energy=sqrt(max(0,prev*prev+older*older-coefficient*prev*older))/Double(values.count)
            return min(1,max(0,(20*log10(max(0.00001,energy))+70)/64))
        }
    }
}
@MainActor final class SystemSpectrum:ObservableObject {
    static let shared=SystemSpectrum()
    @Published private(set) var bands=[Double](repeating:0,count:12)
    @Published private(set) var active=false
    @Published private(set) var status=""
    private var generation=UUID(), wanted=false
    private var stream:SCStream?
    private var sink:SpectrumSamples?
    func setEnabled(_ enabled:Bool){
        guard enabled != wanted else{return}
        wanted=enabled;generation=UUID()
        if let stream {Task {try? await stream.stopCapture()}}
        stream=nil;sink=nil;active=false;bands=Array(repeating:0,count:12)
        guard enabled else{status="";return}
        let id=generation
        status="Connecting to Mac audio…"
        Task {
            do {
                let content=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
                guard id==generation,let display=content.displays.first else{return}
                let config=SCStreamConfiguration()
                config.capturesAudio=true;config.excludesCurrentProcessAudio=true;config.channelCount=1;config.sampleRate=48000
                let receiver=SpectrumSamples(update:{ [weak self] levels in Task {@MainActor in
                    guard let self,self.generation==id else{return};self.bands=levels
                }},failed:{[weak self] error in Task {@MainActor in
                    guard let self,self.generation==id else{return};self.active=false;self.status=error
                }})
                let next=SCStream(filter:SCContentFilter(display:display,excludingWindows:[]),configuration:config,delegate:receiver)
                try next.addStreamOutput(receiver,type:.audio,sampleHandlerQueue:DispatchQueue(label:"local.topdeck.spectrum"))
                try await next.startCapture()
                guard id==generation else{try? await next.stopCapture();return}
                sink=receiver;stream=next;active=true;status="Showing system audio levels."
            } catch {if id==generation {status="System audio is unavailable. Check Screen & System Audio Recording access, then turn the spectrum on again."}}
        }
    }
}
final class ArrivalWatcher {
    enum Kind {case screenshot, airDrop}
    private let queue=DispatchQueue(label:"local.topdeck.arrivals",qos:.utility)
    private var sources:[DispatchSourceFileSystemObject]=[]
    private var known:[URL:Set<String>]=[:]
    private var generation=UUID()
    let received:(Kind,URL)->Void
    init(received:@escaping(Kind,URL)->Void){self.received=received}
    func configure(enabled:Bool) {
        queue.async{[weak self] in
            guard let self else{return}
            generation=UUID()
            sources.forEach{$0.cancel()};sources=[];known=[:]
            guard enabled else{return}
            let files=FileManager.default
            let desktop=files.urls(for:.desktopDirectory,in:.userDomainMask).first
            let download=files.urls(for:.downloadsDirectory,in:.userDomainMask).first
            let custom=(UserDefaults(suiteName:"com.apple.screencapture")?.string(forKey:"location")).map{URL(fileURLWithPath:($0 as NSString).expandingTildeInPath)}
            for folder in Set([custom ?? desktop,download].compactMap{$0}) {start(folder)}
        }
    }
    private func start(_ folder:URL) {
        guard let names=try? FileManager.default.contentsOfDirectory(atPath:folder.path) else{return}
        let fd=open(folder.path,O_EVTONLY)
        guard fd>=0 else{return}
        known[folder]=Set(names)
        let source=DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:[.write,.rename],queue:queue)
        source.setEventHandler{[weak self] in self?.scan(folder)}
        source.setCancelHandler{close(fd)}
        sources.append(source);source.resume()
    }
    private func scan(_ folder:URL){
        guard let names=try? FileManager.default.contentsOfDirectory(atPath:folder.path) else{return}
        let now=Set(names),added=now.subtracting(known[folder] ?? now)
        known[folder]=now
        for name in added where !name.hasPrefix(".") {
            inspect(folder.appendingPathComponent(name),generation:generation,attempt:0)
        }
    }
    private func inspect(_ url:URL,generation id:UUID,attempt:Int){
        guard generation==id,FileManager.default.fileExists(atPath:url.path) else{return}
        if let kind=Self.classify(url) { DispatchQueue.main.async{[received] in received(kind,url)} }
        else if attempt<2 {queue.asyncAfter(deadline:.now()+(attempt==0 ? 0.6 : 1.8)){[weak self] in self?.inspect(url,generation:id,attempt:attempt+1)}}
    }
    static func classify(_ url:URL)->Kind? {
        let length=getxattr(url.path,"com.apple.quarantine",nil,0,0,XATTR_NOFOLLOW)
        if length>0 && length<8192 {
            var bytes=[UInt8](repeating:0,count:length)
            let count=bytes.withUnsafeMutableBytes{getxattr(url.path,"com.apple.quarantine",$0.baseAddress,length,0,XATTR_NOFOLLOW)}
            if count>0 {
                let fields=String(decoding:bytes.prefix(count),as:UTF8.self).lowercased().split(separator:";",omittingEmptySubsequences:false)
                if fields.count>=3 && ["sharingd","airdrop"].contains(String(fields[2])) {return .airDrop}
            }
        }
        if getxattr(url.path,"com.apple.metadata:kMDItemIsScreenCapture",nil,0,0,XATTR_NOFOLLOW)>0 {return .screenshot}
        if let item=MDItemCreateWithURL(nil,url as CFURL),MDItemCopyAttribute(item,"kMDItemIsScreenCapture" as CFString) as? Bool == true {return .screenshot}
        return nil
    }
}
