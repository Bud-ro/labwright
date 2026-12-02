package Lw.Images.Writer with
  Pure,
  Always_Terminates
is

   procedure Emit
     (S            : Store;
      Pool         : Bytes;
      R            : Position;
      B            : in out Bytes;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Result       : out Status)
   with Post => (if Result = Ok then Image_Encodes (S, Pool, R, B));

end Lw.Images.Writer;
