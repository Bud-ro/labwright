with Lw.Octets; use Lw.Octets;
with Lw.Imports;

package body Lw.Png is

   Type_At : constant := 4;
   Type_Len : constant := 4;
   Data_At : constant := 8;
   Checksum_Len : constant := 4;
   Min_Chunk : constant := Data_At + Checksum_Len;

   Vi_Chunk : constant Byte_Array := [16#6e#, 16#69#, 16#56#, 16#49#];
   End_Chunk : constant Byte_Array := [16#49#, 16#45#, 16#4e#, 16#44#];

   function Kind_Is (File : Byte_Array; At_Offset : Big; Kind : Byte_Array) return Boolean is
     (File'First = 0 and then Kind'First = 0
       and then (for all I in Big range 0 .. Type_Len - 1 => File (At_Offset + I) = Kind (I)))
   with Pre => Kind'Length = Type_Len and then Fits (File'Length, At_Offset, Type_Len);

   procedure Embedded (File : Byte_Array; Result : out Outcome; Start : out Big; Len : out Big) is
      At_Chunk    : Big := Signature'Length;
      Checksum_At : Big;
      Sum         : U32;
   begin
      Result := Refused;
      Start := 0;
      Len := 0;
      while At_Chunk + Min_Chunk <= File'Length loop
         pragma Loop_Invariant (At_Chunk >= Signature'Length);
         pragma Loop_Variant (Increases => At_Chunk);
         Checksum_At := At_Chunk + Data_At + Big (Be32 (File, At_Chunk));
         if Checksum_At + Checksum_Len > File'Length then
            return;
         end if;
         if Kind_Is (File, At_Chunk + Type_At, Vi_Chunk) then
            Imports.Crc32 (File, At_Chunk + Type_At, Checksum_At - At_Chunk - Type_At, Sum);
            if Sum /= Be32 (File, Checksum_At) then
               return;
            end if;
            Result := Found;
            Start := At_Chunk + Data_At;
            Len := Checksum_At - Start;
            return;
         end if;
         if Kind_Is (File, At_Chunk + Type_At, End_Chunk) then
            Result := No_File;
            return;
         end if;
         At_Chunk := Checksum_At + Checksum_Len;
      end loop;
      if At_Chunk = File'Length then
         Result := No_File;
      end if;
   end Embedded;

end Lw.Png;
