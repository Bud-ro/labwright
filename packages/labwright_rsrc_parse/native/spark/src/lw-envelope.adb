package body Lw.Envelope is

   function Has_Stream_Header (File : Bytes; At_Offset : Offset; Length : Offset) return Boolean is
      Flags : U8;
      Check : U16;
   begin
      if Length < Stream_At + Min_Stream_Length or else File (At_Offset + Stream_At) /= Method_And_Window then
         return False;
      end if;
      Flags := File (At_Offset + Flags_At);
      Check := Shift_Left (U16 (Method_And_Window), U8_Bits) or U16 (Flags);
      return Check mod Check_Modulus = 0 and then (Flags and Preset_Dictionary) = 0;
   end Has_Stream_Header;

   function Declared_Length (File : Bytes; At_Offset : Offset; Length : Offset) return Optional_Offset is
      Declared : Offset;
   begin
      if not Has_Stream_Header (File, At_Offset, Length) then
         return None;
      end if;
      Declared := Octets.Word (File, At_Offset);
      if Declared > Tables.Max_Inflated_Bytes or else Declared / Max_Expansion > Length - Stream_At then
         return None;
      end if;
      return Declared;
   end Declared_Length;

end Lw.Envelope;
