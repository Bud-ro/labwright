with Lw.Cells.Writer;

package body Lw.Descriptors is

   procedure Put_Descriptor (D : Descriptor; B : in out Bytes; At_Offset : Offset) is
   begin
      for W in Descriptor_Word loop
         Writer.Put_Word (B, At_Offset + Word_At (W), Value_Of (D, W));
         pragma Loop_Invariant
           (for all V in Descriptor_Word'First .. W => Word_Image (Value_Of (D, V), B, At_Offset + Word_At (V)));
         pragma Loop_Invariant
           (for all J in B'Range =>
              (if J < At_Offset or else J >= At_Offset + Word_At (W) + Width (Be32_Word)
               then B (J) = B'Loop_Entry (J)));
      end loop;
   end Put_Descriptor;

   procedure Lemma_Word_Read_Back (Value : U32; B : Bytes; At_Offset : Offset) is
   begin
      pragma Assert (U32 (B (At_Offset)) = Shift_Right (Value, 3 * U8_Bits));
      pragma Assert (U32 (B (At_Offset + 1)) = (Shift_Right (Value, 2 * U8_Bits) and U32 (U8'Last)));
      pragma Assert (U32 (B (At_Offset + 2)) = (Shift_Right (Value, U8_Bits) and U32 (U8'Last)));
      pragma Assert (U32 (B (At_Offset + 3)) = (Value and U32 (U8'Last)));
   end Lemma_Word_Read_Back;

   procedure Lemma_Unique (D : Descriptor; X : Bytes; Y : Bytes; At_Offset : Offset) is
   begin
      for W in Descriptor_Word loop
         pragma Assert (Word_Image (Value_Of (D, W), X, At_Offset + Word_At (W)));
         pragma Loop_Invariant (Agree (X, Y, At_Offset, At_Offset + Word_At (W) + Width (Be32_Word)));
      end loop;
   end Lemma_Unique;

   procedure Lemma_Read_Back (D : Descriptor; B : Bytes; At_Offset : Offset) is
   begin
      for W in Descriptor_Word loop
         Lemma_Word_Read_Back (Value_Of (D, W), B, At_Offset + Word_At (W));
         pragma Loop_Invariant
           (for all V in Descriptor_Word'First .. W =>
              Get_Word (B, At_Offset + Word_At (V)) = Value_Of (D, V));
      end loop;
      pragma Assert (Get_Word (B, At_Offset + Word_At (Id_Word)) = D.Section_Id);
      pragma Assert (Get_Word (B, At_Offset + Word_At (Name_Offset_Word)) = D.Name_Offset);
      pragma Assert (Get_Word (B, At_Offset + Word_At (Sec_Rel_Word)) = D.Sec_Rel);
      pragma Assert (Get_Word (B, At_Offset + Word_At (Last_Word)) = D.Word16);
   end Lemma_Read_Back;

   procedure Lemma_Frame (D : Descriptor; X : Bytes; Y : Bytes; At_Offset : Offset) is
   begin
      for W in Descriptor_Word loop
         pragma Assert (Word_Image (Value_Of (D, W), X, At_Offset + Word_At (W)));
         pragma Loop_Invariant
           (for all V in Descriptor_Word'First .. W => Word_Image (Value_Of (D, V), Y, At_Offset + Word_At (V)));
      end loop;
   end Lemma_Frame;

end Lw.Descriptors;
