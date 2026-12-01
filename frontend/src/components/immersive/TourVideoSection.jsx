import React, { useEffect, useRef, useState } from "react";
import { CalendarCheck, MessageCircle, Play, Pause, Volume2, VolumeX } from "lucide-react";
import { openWhatsApp, openWhatsAppDirect, WA_MESSAGES } from "@/lib/whatsapp";

// The tour video of the live landing (half of its visits press play), right after the flight.
// Same phone frame, controls and CSS classes as the hero; tracked as its own Radar video.
const TourVideoSection = () => {
  const videoRef = useRef(null);
  const [isMuted, setIsMuted] = useState(true);
  const [isPlaying, setIsPlaying] = useState(false);

  // Download and play only once it shows up (4G visitors who never get here pull no video).
  useEffect(() => {
    const video = videoRef.current;
    if (!video || typeof window.IntersectionObserver === "undefined") return undefined;
    const io = new window.IntersectionObserver((entries) => {
      if (!entries.some((e) => e.isIntersecting)) return;
      io.disconnect();
      const p = video.play();
      if (p && typeof p.catch === "function") p.catch(() => {});
    });
    io.observe(video);
    return () => io.disconnect();
  }, []);

  const togglePlay = () => {
    const v = videoRef.current;
    if (v) { if (v.paused) v.play(); else v.pause(); }
  };
  const toggleMute = () => {
    const v = videoRef.current;
    if (v) { v.muted = !v.muted; setIsMuted(v.muted); }
  };

  return (
    <section id="tour" className="relative overflow-hidden pt-20 pb-16 md:pt-28 md:pb-24" data-testid="exp-tour-section">
      <div className="container-lp">
        <div className="mx-auto mb-10 max-w-2xl text-center">
          <div className="section-eyebrow mb-4 justify-center" style={{ display: "inline-flex" }}>Tour virtual</div>
          <h2 className="section-title mb-4">Agora veja o <em>tour completo</em></h2>
          <p className="font-sans text-base text-[#F0F5FA]/70 md:text-lg">
            Fachada, lazer e apartamento em um minuto. Ative o som e mostre para a sua família.
          </p>
        </div>

        <div className="mb-8 flex justify-center">
          <div className="device-mock">
            <div className="device-mock-glow" aria-hidden="true" />
            <div className="device-mock-notch" />
            <div className="device-mock-screen">
              <video
                ref={videoRef}
                data-radar-video="exp-tour"
                className="h-full w-full object-cover"
                poster="/tour-poster.jpg"
                muted
                loop
                playsInline
                preload="none"
                aria-label="Tour virtual do lançamento"
                data-testid="exp-tour-video"
                onPlay={() => setIsPlaying(true)}
                onPause={() => setIsPlaying(false)}
                onVolumeChange={(e) => setIsMuted(e.currentTarget.muted)}
              >
                <source src="/tour-video-720.mp4" type="video/mp4" />
              </video>
              <div className="hero-video-controls">
                <button type="button" className="hero-video-btn" onClick={togglePlay} aria-label={isPlaying ? "Pausar vídeo" : "Tocar vídeo"}>
                  {isPlaying ? <Pause size={16} /> : <Play size={16} />}
                </button>
                <button type="button" className="hero-video-btn" onClick={toggleMute} aria-label={isMuted ? "Ativar som" : "Desativar som"}>
                  {isMuted ? <VolumeX size={16} /> : <Volume2 size={16} />}
                </button>
              </div>
            </div>
          </div>
        </div>

        <div className="mx-auto max-w-3xl">
          <div className="hero-video-cta-strip">
            <div className="min-w-0 flex-1">
              <p className="mb-1 font-display text-lg leading-tight text-[#F0F5FA] md:text-xl">Gostou do que viu?</p>
              <p className="font-sans text-sm leading-snug text-[#F0F5FA]/75">
                Agende uma visita ao decorado ou fale direto com um corretor especialista.
              </p>
            </div>
            <div className="flex w-full shrink-0 flex-col gap-3 sm:w-auto sm:flex-row">
              <button className="btn-gold whitespace-nowrap" onClick={() => openWhatsApp(WA_MESSAGES.visit, "exp-tour-visita")} data-testid="exp-tour-visit">
                <CalendarCheck size={16} /> Agendar visita
              </button>
              <button className="btn-outline-gold whitespace-nowrap" onClick={() => openWhatsAppDirect(WA_MESSAGES.finalCta, "exp-tour-corretor")} data-testid="exp-tour-talk">
                <MessageCircle size={16} /> Falar com corretor
              </button>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
};

export default TourVideoSection;
