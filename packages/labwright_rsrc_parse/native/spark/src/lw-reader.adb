package body Lw.Reader is

   use type Lw.Tables.Column_Id;

   function Column_Readable (Doc : Bytes; Column : Tables.Column_Id) return Boolean is (Column_Fits (Doc, Column));

   procedure Check (Doc : Bytes; Valid : out Boolean) is
   begin
      Valid := False;
      if not Has_Header (Doc) then
         return;
      end if;
      for Column in Tables.Column_Id loop
         pragma
           Loop_Invariant
             (for all Earlier in Tables.Column_Id => (if Earlier < Column then Column_Readable (Doc, Earlier)));
         if not Column_Readable (Doc, Column) then
            return;
         end if;
      end loop;
      Valid := True;
   end Check;

   function Rows (Doc : Bytes; Column : Tables.Column_Id) return Offset is
   begin
      pragma Assert (Column_Readable (Doc, Column));
      return Offset (Column_Length (Doc, Column));
   end Rows;

   function First (Doc : Bytes; Column : Tables.Column_Id) return Offset with
     Pre  => Readable (Doc),
     Post =>
       First'Result <= Doc'Length
       and then
         Document.Scalar_Bytes (Tables.Column_Scalar (Column), Rows (Doc, Column)) <= Doc'Length - First'Result
   is
   begin
      pragma Assert (Column_Readable (Doc, Column));
      return Offset (Column_At (Doc, Column));
   end First;

   function Byte_Cell (Doc : Bytes; Column : Tables.Column_Id; Row : Offset) return U8 is
      At_Column : constant Offset := First (Doc, Column);
   begin
      return Doc (At_Column + Row);
   end Byte_Cell;

   function Half_Cell (Doc : Bytes; Column : Tables.Column_Id; Row : Offset) return U16 is
      At_Column : constant Offset := First (Doc, Column);
   begin
      return Octets.Host_U16 (Doc, At_Column + Octets.U16_Size * Row);
   end Half_Cell;

   function Word_Cell (Doc : Bytes; Column : Tables.Column_Id; Row : Offset) return U32 is
      At_Column : constant Offset := First (Doc, Column);
   begin
      return Octets.Host_U32 (Doc, At_Column + Octets.U32_Size * Row);
   end Word_Cell;

   function Double_Cell (Doc : Bytes; Column : Tables.Column_Id; Row : Offset) return U64 is
      At_Column : constant Offset := First (Doc, Column);
   begin
      return Octets.Host_U64 (Doc, At_Column + Octets.U64_Size * Row);
   end Double_Cell;

end Lw.Reader;
