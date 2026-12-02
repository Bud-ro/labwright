with Lw.Cells;
with Lw.Octets;

package Lw.Descriptors with
  Pure,
  Always_Terminates
is

   use Lw.Cells;

   Descriptor_Size : constant := 20;

   type Descriptor is record
      Section_Id  : U32;
      Name_Offset : U32;
      Sec_Rel     : U32;
      Word16      : U32;
   end record;

   type Descriptor_Word is (Id_Word, Name_Offset_Word, Reserved_Word, Sec_Rel_Word, Last_Word);

   function Word_At (W : Descriptor_Word) return Offset is (Octets.Be32_Size * Descriptor_Word'Pos (W));

   function Value_Of (D : Descriptor; W : Descriptor_Word) return U32 is
     (case W is
        when Id_Word => D.Section_Id,
        when Name_Offset_Word => D.Name_Offset,
        when Reserved_Word => 0,
        when Sec_Rel_Word => D.Sec_Rel,
        when Last_Word => D.Word16);

   function Descriptor_Image (D : Descriptor; B : Bytes; At_Offset : Offset) return Boolean is
     (Octets.Fits (B, At_Offset, Descriptor_Size)
      and then (for all W in Descriptor_Word => Word_Image (Value_Of (D, W), B, At_Offset + Word_At (W))))
   with Ghost;

   function Get_Word (B : Bytes; At_Offset : Offset) return U32 is
     (Shift_Left (U32 (B (At_Offset)), 3 * U8_Bits)
      or Shift_Left (U32 (B (At_Offset + 1)), 2 * U8_Bits)
      or Shift_Left (U32 (B (At_Offset + 2)), U8_Bits)
      or U32 (B (At_Offset + 3)))
   with Pre => Octets.Fits (B, At_Offset, Width (Be32_Word));

   function Read_Descriptor (B : Bytes; At_Offset : Offset) return Descriptor is
     ((Section_Id  => Get_Word (B, At_Offset + Word_At (Id_Word)),
       Name_Offset => Get_Word (B, At_Offset + Word_At (Name_Offset_Word)),
       Sec_Rel     => Get_Word (B, At_Offset + Word_At (Sec_Rel_Word)),
       Word16      => Get_Word (B, At_Offset + Word_At (Last_Word))))
   with Pre => Octets.Fits (B, At_Offset, Descriptor_Size);

   procedure Put_Descriptor (D : Descriptor; B : in out Bytes; At_Offset : Offset) with
     Pre  => Octets.Fits (B, At_Offset, Descriptor_Size),
     Post =>
       Descriptor_Image (D, B, At_Offset) and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Descriptor_Size);

   procedure Lemma_Word_Read_Back (Value : U32; B : Bytes; At_Offset : Offset) with
     Ghost,
     Pre  => Octets.Fits (B, At_Offset, Width (Be32_Word)) and then Word_Image (Value, B, At_Offset),
     Post => Get_Word (B, At_Offset) = Value;

   procedure Lemma_Unique (D : Descriptor; X : Bytes; Y : Bytes; At_Offset : Offset) with
     Ghost,
     Pre  => Descriptor_Image (D, X, At_Offset) and then Descriptor_Image (D, Y, At_Offset),
     Post => Agree (X, Y, At_Offset, At_Offset + Descriptor_Size);

   procedure Lemma_Read_Back (D : Descriptor; B : Bytes; At_Offset : Offset) with
     Ghost,
     Pre  => Descriptor_Image (D, B, At_Offset),
     Post => Read_Descriptor (B, At_Offset) = D;

   procedure Lemma_Frame (D : Descriptor; X : Bytes; Y : Bytes; At_Offset : Offset) with
     Ghost,
     Pre  =>
       Descriptor_Image (D, X, At_Offset)
       and then X'Length = Y'Length
       and then Agree (X, Y, At_Offset, At_Offset + Descriptor_Size),
     Post => Descriptor_Image (D, Y, At_Offset);

end Lw.Descriptors;
