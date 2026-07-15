//+------------------------------------------------------------------+
//|                                              SMC_Logger.mqh      |
//|  Centralised alert + Experts-log dispatch so every module logs   |
//|  consistently and respects the user's alert channel toggles.     |
//+------------------------------------------------------------------+
#ifndef SMC_LOGGER_MQH
#define SMC_LOGGER_MQH

class CTradeLogger
  {
private:
   bool m_popup, m_push, m_email, m_sound, m_detailed;
   string m_eaTag;

public:
   void Init(const string eaTag,const bool popup,const bool push,const bool email,const bool sound,const bool detailed)
     {
      m_eaTag=eaTag; m_popup=popup; m_push=push; m_email=email; m_sound=sound; m_detailed=detailed;
     }

   void Notify(const string message)
     {
      string full=m_eaTag+" | "+message;
      Print(full);
      if(m_popup) Alert(full);
      if(m_push)  SendNotification(full);
      if(m_email) SendMail(m_eaTag,full);
      if(m_sound) PlaySound("alert.wav");
     }

   void Log(const string message)
     {
      if(m_detailed) Print(m_eaTag+" | "+message);
     }

   void LogAlways(const string message)
     {
      Print(m_eaTag+" | "+message);
     }
  };

#endif // SMC_LOGGER_MQH
