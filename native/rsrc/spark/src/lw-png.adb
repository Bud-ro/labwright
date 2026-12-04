with Lw.Octets; use Lw.Octets;
with Lw.Imports;

package body Lw.Png is

   Type_At : constant := 4;
   Type_Len : constant := 4;
   Data_At : constant := 8;
   Checksum_Len : constant := 4;
   Min_Chunk : constant := Data_At + Checksum_Len;

   Vi_Chunk : constant Bytes := [16#6e#, 16#69#, 16#56#, 16#49#];
   End_Chunk : constant Bytes := [16#49#, 16#45#, 16#4e#, 16#44#];

   function Kind_Is (File : Bytes; At_Offset : Big; Kind : Bytes) return Boolean is
     (for all I in Big range 0 .. Type_Len - 1 => File (At_Offset + I) = Kind (I))
   with Pre => Kind'Length = Type_Len and then Fits (File'Length, At_Offset, Type_Len);

   procedure Embedded (File : Bytes; Found : out Boolean; Start : out Big; Len : out Big) is
      At_Chunk    : Big := Signature'Length;
      Checksum_At : Big;
      Sum         : U32;
   begin
      Found := False;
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
            Found := True;
            Start := At_Chunk + Data_At;
            Len := Checksum_At - Start;
            return;
         end if;
         if Kind_Is (File, At_Chunk + Type_At, End_Chunk) then
            return;
         end if;
         At_Chunk := Checksum_At + Checksum_Len;
      end loop;
   end Embedded;

end Lw.Png;
