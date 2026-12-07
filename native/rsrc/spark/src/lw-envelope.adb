with Lw.Octets; use Lw.Octets;

package body Lw.Envelope is

   procedure Declared (Payload : Byte_Array; Is_Envelope : out Boolean; Len : out Big) is
      Flags : U8;
   begin
      Is_Envelope := False;
      Len := 0;
      if Payload'Length < Min_Len or else Payload (Stream_At) /= Method_And_Window then
         return;
      end if;
      Flags := Payload (Flags_At);
      if (Big (Method_And_Window) * U8_Modulus + Big (Flags)) mod Check_Modulus /= 0
        or else (Flags and Preset_Dictionary) /= 0
      then
         return;
      end if;
      Len := Big (Be32 (Payload, 0));
      if Len > Max_Declared or else Len > Max_Expansion * (Payload'Length - Stream_At) then
         Len := 0;
         return;
      end if;
      Is_Envelope := True;
   end Declared;

end Lw.Envelope;
