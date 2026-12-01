with Lw.Document;
with Lw.Octets;
with Lw.Tables;

package Lw.Reader with
  Pure,
  Always_Terminates
is

   use type Lw.Tables.Scalar;

   function Has_Header (Doc : Bytes) return Boolean is (Doc'Length >= Document.Header_Bytes);

   function Column_At (Doc : Bytes; Column : Tables.Column_Id) return U64 is
     (Octets.Host_U64 (Doc, Document.Column_Offsets_At + Octets.U64_Size * Tables.Column_Id'Pos (Column)))
   with Pre => Has_Header (Doc);

   function Column_Length (Doc : Bytes; Column : Tables.Column_Id) return U64 is
     (Octets.Host_U64 (Doc, Document.Column_Lengths_At + Octets.U64_Size * Tables.Column_Id'Pos (Column)))
   with Pre => Has_Header (Doc);

   function Column_Fits (Doc : Bytes; Column : Tables.Column_Id) return Boolean is
     (Column_Length (Doc, Column) <= Document.Max_Length
      and then Column_At (Doc, Column) <= U64 (Doc'Length)
      and then
        U64 (Document.Scalar_Bytes (Tables.Column_Scalar (Column), Offset (Column_Length (Doc, Column))))
        <= U64 (Doc'Length) - Column_At (Doc, Column))
   with Pre => Has_Header (Doc);

   function Column_Readable (Doc : Bytes; Column : Tables.Column_Id) return Boolean with
     Pre  => Has_Header (Doc),
     Post => Column_Readable'Result = Column_Fits (Doc, Column);

   function Readable (Doc : Bytes) return Boolean is
     (Has_Header (Doc) and then (for all Column in Tables.Column_Id => Column_Readable (Doc, Column)));

   procedure Check (Doc : Bytes; Valid : out Boolean) with
     Post => Valid = Readable (Doc);

   function Rows (Doc : Bytes; Column : Tables.Column_Id) return Offset with
     Pre  => Readable (Doc),
     Post => Rows'Result = Offset (Column_Length (Doc, Column)) and then Column_Fits (Doc, Column);

   function Is_Byte (Column : Tables.Column_Id) return Boolean is
     (Tables.Column_Scalar (Column) = Tables.Scalar_U8);

   function Is_Half (Column : Tables.Column_Id) return Boolean is
     (Tables.Column_Scalar (Column) in Tables.Scalar_U16 | Tables.Scalar_I16);

   function Is_Word (Column : Tables.Column_Id) return Boolean is
     (Tables.Column_Scalar (Column) in Tables.Scalar_U32 | Tables.Scalar_I32);

   function Is_Double (Column : Tables.Column_Id) return Boolean is
     (Tables.Column_Scalar (Column) = Tables.Scalar_F64);

   function Byte_Cell (Doc : Bytes; Column : Tables.Column_Id; Row : Offset) return U8 with
     Pre => Readable (Doc) and then Is_Byte (Column) and then Row < Rows (Doc, Column);

   function Half_Cell (Doc : Bytes; Column : Tables.Column_Id; Row : Offset) return U16 with
     Pre => Readable (Doc) and then Is_Half (Column) and then Row < Rows (Doc, Column);

   function Word_Cell (Doc : Bytes; Column : Tables.Column_Id; Row : Offset) return U32 with
     Pre => Readable (Doc) and then Is_Word (Column) and then Row < Rows (Doc, Column);

   function Double_Cell (Doc : Bytes; Column : Tables.Column_Id; Row : Offset) return U64 with
     Pre => Readable (Doc) and then Is_Double (Column) and then Row < Rows (Doc, Column);

end Lw.Reader;
